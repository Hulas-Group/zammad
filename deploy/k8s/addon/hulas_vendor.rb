# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Passes a ticket on to an outside company and back. Vendors have no access to Zammad's tickets: they only reach
# their own screen, which shows what was written to them. IT stays the owner and checks each fix.
module HulasVendor
  PERMISSION = 'hulas_vendor'.freeze
  ROLE       = 'Vendor'.freeze
  DAYS       = 'hulas_vendor_remind_days'.freeze
  FIELDS     = %w[vendor_org vendor_step].freeze
  ACTIVE     = %w[sent fixed].freeze
  # Event => the step it needs and the step that follows.
  STEPS      = {
    'sent'     => [[nil, '', 'done'], 'sent'],
    'message'  => [ACTIVE, nil],
    'fixed'    => [%w[sent], 'fixed'],
    'returned' => [%w[fixed], 'sent'],
    'accepted' => [ACTIVE, 'done'],
    'recalled' => [ACTIVE, ''],
  }.freeze

  module_function

  def ready?
    (FIELDS - Ticket.column_names).empty?
  end

  def people(company_id)
    User.with_permissions(PERMISSION).where(organization_id: company_id)
  end

  # The person IT chose. Without one, or when that person has left, everybody at the company.
  def person(ticket, company_id)
    return if company_id.nil?

    sent = events(ticket, company_id).select { |article| article.preferences['hulas_vendor']['event'] == 'sent' }.last # rubocop:disable Performance/Detect
    id   = sent&.preferences&.dig('hulas_vendor', 'person_id')
    people(company_id).find_by(id: id) if id
  end

  def companies
    Organization.where(active: true, id: User.with_permissions(PERMISSION).reorder(nil).select(:organization_id)).reorder(:name)
  end

  def vendor?(user)
    user.present? && user.active && user.organization_id.present? && user.permissions?(PERMISSION)
  end

  def tickets(user)
    return Ticket.none if !ready? || !vendor?(user)

    Ticket.where(vendor_org: user.organization_id, vendor_step: ACTIVE + ['done'])
  end

  def events(ticket, company_id = nil)
    Ticket::Article.where(ticket_id: ticket.id, internal: true).reorder(:created_at, :id).select do |article|
      data = article.preferences['hulas_vendor']
      data && (company_id.nil? || data['company_id'] == company_id)
    end
  end

  # The messages for this company, and the first message if IT shared it.
  def messages(ticket, company_id)
    own    = events(ticket, company_id)
    shared = own.filter_map { |article| article.preferences.dig('hulas_vendor', 'shared_id') }
    Ticket::Article.where(ticket_id: ticket.id, id: shared, internal: false).to_a + own
  end

  def act(ticket, event, user:, text:, company_id: nil, **extra)
    allowed, step = STEPS.fetch(event)
    article = nil

    UserInfo.with_user_id(user.id) do
      Transaction.execute(reset_user_id: false, disable_notification: true, interface_handle: 'application_server') do
        ticket.lock!
        raise Exceptions::UnprocessableContent, __('Somebody else was faster. Please load the ticket again.') if allowed.exclude?(ticket.vendor_step)

        company = Organization.find(company_id || ticket.vendor_org)
        change(ticket, event, step, company, user)
        article = write(ticket, event, company, user, { text: text, **extra })
      end
    end
    article
  end

  def change(ticket, event, step, company, user)
    return if !step

    ticket.vendor_step = step
    ticket.vendor_org  = event == 'recalled' ? nil : company.id
    ticket.owner_id    = user.id if event == 'sent' && ticket.owner_id == 1
    ticket.state       = Ticket::State.find_by!(name: event == 'accepted' ? 'closed' : 'open') if event != 'recalled'
    ticket.save!
  end

  def write(ticket, event, company, user, content)
    article = Ticket::Article.new(
      ticket_id: ticket.id, internal: true, content_type: 'text/plain', body: content[:text],
      from: user.fullname, to: vendor?(user) ? 'IT' : company.name,
      type: Ticket::Article::Type.find_by!(name: 'note'), sender: Ticket::Article::Sender.find_by!(name: 'Agent'),
      preferences: { 'hulas_vendor' => { 'event' => event, 'company_id' => company.id, 'company' => company.name, 'shared_id' => content[:shared_id], 'person_id' => content[:person_id], 'by_vendor' => vendor?(user) }.compact }
    )
    article.attachments = content[:files] || []
    article.save!
    article
  end

  module TicketChanges
    extend ActiveSupport::Concern

    included do
      before_update :finish_vendor_work
    end

    private

    def finish_vendor_work
      return if !HulasVendor.ready? || !state_id_changed? || ACTIVE.exclude?(vendor_step)

      self.vendor_step = 'done' if Ticket::State.by_category_ids(:closed).include?(state_id) || state.state_type.name == 'merged'
    end
  end

  # Fields that only IT needs, on every way a ticket leaves the server.
  module ItFields
    def filter_unauthorized_attributes(attributes)
      without_it_fields(super)
    end

    def serializable_hash(options = nil)
      without_it_fields(super)
    end

    private

    def without_it_fields(attributes)
      agent = UserInfo.assets ? UserInfo.assets.agent? : agent_asks?
      agent ? attributes : attributes.except(*FIELDS, *HulasBoard::FIELDS)
    end

    # Without a person it is Zammad itself, for example a scheduled job.
    def agent_asks?
      id = UserInfo.current_user_id
      id.nil? || id == 1 || User.lookup(id: id)&.permissions?(%w[ticket.agent admin]) || false
    end
  end

  # An email from a vendor must never reach staff, whatever ticket it belongs to.
  module EmailReply
    extend ActiveSupport::Concern

    included do
      before_create :keep_vendor_email_internal
    end

    private

    def keep_vendor_email_internal
      return if type&.name != 'email' || sender&.name != 'Customer'

      user = User.lookup(id: created_by_id)
      return if !HulasVendor.vendor?(user) || ticket.customer_id == user.id

      # As a note, because Zammad would send an email of an agent to somebody.
      self.internal = true
      self.type     = Ticket::Article::Type.find_by!(name: 'note')
      self.sender   = Ticket::Article::Sender.find_by!(name: 'Agent')
      return if !HulasVendor.tickets(user).exists?(id: ticket_id)

      preferences['hulas_vendor'] = { 'event' => 'message', 'company_id' => user.organization_id, 'company' => user.organization.name, 'by_vendor' => true }
    end
  end

  # Zammad opens a ticket again when an email arrives for it.
  module KeepState
    def run(channel, mail, transaction_params)
      result = super
      ticket = Ticket.find_by(id: mail[:'x-zammad-ticket-id']) if mail[:'x-zammad-ticket-id']
      user   = User.find_by(email: mail[:from_email].to_s.downcase) if ticket
      mail[:'x-zammad-ticket-followup-state'] = ticket.state.name if HulasVendor.vendor?(user) && ticket.customer_id != user.id
      result
    end
  end
end

# Emails to both sides, from the support mailbox.
module HulasVendorMail
  module_function

  # Both return false when nobody got the email, so the screen can say so.
  def tell_vendor(ticket, company_id, text)
    url = "#{HulasMail.site}/#vendor/#{ticket.id}"
    person = HulasVendor.person(ticket, company_id)
    people = person ? [person] : HulasVendor.people(company_id).to_a
    people.each { |user| HulasNotices.tell(user, ticket, 'vendor', UserInfo.current_user_id || 1) }
    people.map { |user| mail(user, ticket, text, url) }.any?
  end

  def tell_it(ticket, user, text)
    owner = ticket.owner
    staff = owner.id != 1 && owner.active && !owner.out_of_office? ? [owner] : HulasAutoAssign.agents(ticket.group_id)
    staff.each do |person|
      HulasNotices.tell(person, ticket, ticket.vendor_step == 'fixed' ? 'fixed' : 'note', user.id)
    end
    staff.map { |person| mail(person, ticket, text, "#{HulasMail.site}/#ticket/zoom/#{ticket.id}") }.any?
  end

  def mail(user, ticket, text, url)
    subject = "[#{Setting.get('ticket_hook')}#{ticket.number}] #{ticket.title}"
    body    = ERB::Util.html_escape(text).gsub("\n", '<br>')
    deliver(user, subject, "<p>#{body}</p><p><a href=\"#{url}\">Open the ticket</a></p>",
            references: ["<vendor.#{ticket.id}.#{user.id}@#{Setting.get('fqdn')}>"])
  end

  def deliver(user, subject, content, **)
    return false if user.email.blank?

    NotificationFactory::Mailer.deliver(
      recipient: user, subject: subject, content_type: 'text/html', **,
      body: "<div style=\"font-family:Segoe UI,Arial,sans-serif;font-size:14px\"><p>Hello #{ERB::Util.html_escape(user.firstname)},</p>#{content}<p>#{ERB::Util.html_escape(Setting.get('product_name'))}</p></div>"
    )
    true
  rescue => e
    Rails.logger.error "Could not send the vendor email to user #{user.id}: #{e.message}"
    false
  end

  # Runs each morning. One email per person, with the tickets that had no answer for a while.
  def remind
    days = Setting.known?(HulasVendor::DAYS) ? Setting.get(HulasVendor::DAYS).to_i : 0
    return if !HulasVendor.ready? || !days.positive? || !HulasReports.working_day?

    Ticket.where(vendor_step: 'sent').group_by(&:vendor_org).each do |company_id, tickets|
      silent = tickets.select { |ticket| silent?(ticket, company_id, days) }
      next if silent.empty?

      chosen = silent.index_with { |ticket| HulasVendor.person(ticket, company_id) }
      HulasVendor.people(company_id).each { |user| ask_again(user, silent.select { |ticket| [nil, user].include?(chosen[ticket]) }) }
    end
  end

  def ask_again(user, tickets)
    return if tickets.empty?

    rows = tickets.map { |ticket| "<li><a href=\"#{HulasMail.site}/#vendor/#{ticket.id}\">#{ERB::Util.html_escape("##{ticket.number} #{ticket.title}")}</a></li>" }.join
    deliver(user, "Waiting for your answer: #{tickets.size}", "<p>We are still waiting for your answer:</p><ul>#{rows}</ul>")
  end

  def silent?(ticket, company_id, days)
    last = HulasVendor.events(ticket, company_id).last
    return false if !last || last.preferences.dig('hulas_vendor', 'by_vendor')

    waited = (Time.current.to_date - last.created_at.to_date).to_i
    waited.positive? && (waited % days).zero?
  end
end

module HulasVendorStats
  module_function

  # Numbers per company for the dashboard.
  def numbers(tickets, range)
    return [] if !HulasVendor.ready?

    open  = tickets.where(vendor_step: HulasVendor::ACTIVE).group(:vendor_org, :vendor_step).count
    found = Hash.new { |hash, id| hash[id] = { minutes: [], returned: 0 } }
    log(tickets, range).group_by { |article| [article.ticket_id, article.preferences['hulas_vendor']['company_id']] }.each do |(_, company_id), articles|
      collect(found[company_id], articles, range)
    end

    Organization.where(id: open.keys.map(&:first) | found.keys).reorder(:name).map { |company| row(company, open, found[company.id]) }
  end

  def row(company, open, found)
    minutes = found[:minutes].sort
    {
      name: company.name, with_vendor: open[[company.id, 'sent']] || 0, to_check: open[[company.id, 'fixed']] || 0,
      fixed: minutes.size, fix_minutes: minutes[minutes.size / 2]&.round, returned: found[:returned]
    }
  end

  def log(tickets, range)
    Ticket::Article.where(ticket_id: tickets.select(:id), internal: true, created_at: ..range.end)
      .where('ticket_articles.preferences LIKE ?', '%hulas_vendor%').reorder(:created_at, :id)
      .select { |article| article.preferences['hulas_vendor'] }
  end

  def collect(result, articles, range)
    since = nil
    articles.each do |article|
      event  = article.preferences['hulas_vendor']['event']
      inside = range.cover?(article.created_at)
      since  = article.created_at if %w[sent returned].include?(event)
      result[:returned] += 1 if event == 'returned' && inside
      next if event != 'fixed' || !since

      result[:minutes] << ((article.created_at - since) / 60) if inside
      since = nil
    end
  end
end

Rails.application.config.to_prepare do
  Ticket.include(HulasVendor::TicketChanges)
  Ticket.prepend(HulasVendor::ItFields)
  Ticket::Article.include(HulasVendor::EmailReply)
  Channel::Filter::FollowUpPossibleCheck.singleton_class.prepend(HulasVendor::KeepState)
end
