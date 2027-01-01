# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# The board of the IT team: its columns follow the ticket states, so nothing has to be kept in step by hand.
module HulasBoard
  PERMISSION = %w[hulas_scrum admin].freeze
  LIMITS     = 'hulas_board_limits'.freeze
  FIELDS     = %w[sprint_number work_size blocked_reason].freeze
  LIMITED    = %w[open pending].freeze
  # Column => the state a ticket gets there. Vendor tickets only move with the vendor buttons.
  COLUMNS    = { 'new' => 'new', 'open' => 'open', 'pending' => 'pending reminder', 'vendor' => nil, 'closed' => 'closed' }.freeze
  NAMES      = { 'new' => 'New', 'open' => 'In progress', 'pending' => 'Waiting for staff', 'vendor' => 'Vendor', 'closed' => 'Solved' }.freeze
  # A ticket without a size counts as a small one.
  POINTS     = { 's' => 1, 'm' => 3, 'l' => 5 }.freeze

  module_function

  def ready?
    (FIELDS - Ticket.column_names).empty? && HulasVendor.ready? && Setting.exists?(name: HulasSprints::NAME)
  end

  def manager?(user)
    user.permissions?(PERMISSION)
  end

  def column(ticket)
    return 'closed' if closed_ids.include?(ticket.state_id)
    return 'vendor' if HulasVendor::ACTIVE.include?(ticket.vendor_step)

    type = ticket.state.state_type.name
    return 'pending' if type.start_with?('pending')

    type == 'new' ? 'new' : 'open'
  end

  def closed_ids
    Ticket::State.by_category_ids(:closed)
  end

  def closed_at(ticket)
    ticket.last_close_at || ticket.close_at || ticket.updated_at if closed_ids.include?(ticket.state_id)
  end

  def points(ticket)
    POINTS.fetch(ticket.work_size, 1)
  end

  def limits
    Setting.get(LIMITS).presence || {}
  end

  # Somebody else may have moved the card since this page was loaded, so the old column has to match.
  def move(ticket, from, to, user)
    now = column(ticket)
    return if now == to
    raise Exceptions::UnprocessableContent, "Somebody already moved this ticket to \"#{NAMES[now]}\"." if now != from
    raise Exceptions::UnprocessableContent, __('A vendor works on this ticket. Open it to take it back or to check the fix.') if now == 'vendor'
    raise Exceptions::UnprocessableContent, __('This column does not exist.') if COLUMNS[to].nil?

    ticket.state        = Ticket::State.find_by!(name: COLUMNS[to])
    ticket.pending_time = 2.days.from_now if to == 'pending'
    ticket.owner_id     = user.id if ticket.owner_id == 1 && to != 'new'
  end

  # The same email as an answer in the ticket.
  def ask(ticket, text, user)
    lines     = ERB::Util.html_escape(text).gsub("\n", '<br>')
    signature = ticket.group.signature
    signature = signature&.active ? NotificationFactory::Renderer.new(objects: { user: user, ticket: ticket }, template: signature.body).render : ''
    Ticket::Article.create!(
      ticket_id: ticket.id, internal: false, content_type: 'text/html', body: "<p>#{lines}</p>#{signature}", subject: ticket.title, to: ticket.customer.email,
      type: Ticket::Article::Type.find_by!(name: ticket.customer.email.present? ? 'email' : 'note'), sender: Ticket::Article::Sender.find_by!(name: 'Agent'), preferences: { 'subtype' => 'reply' }
    )
  end

  # When each ticket came into its column, from the ticket history.
  def since(tickets)
    found = changes(tickets, %w[state vendor_step]).group(:o_id).maximum(:created_at)
    tickets.to_h { |ticket| [ticket.id, found[ticket.id] || ticket.created_at] }
  end

  def changes(tickets, names)
    History.where(
      history_object_id:    History::Object.where(name: 'Ticket').select(:id),
      history_attribute_id: History::Attribute.where(name: names).select(:id),
      o_id:                 tickets.map(&:id)
    )
  end

  module TicketChanges
    extend ActiveSupport::Concern

    included do
      before_update :finish_board_work
    end

    private

    def finish_board_work
      self.blocked_reason = '' if HulasBoard.ready? && state_id_changed? && blocked_reason.present? && HulasBoard.closed_ids.include?(state_id)
    end
  end
end

# Sprints are few and small, so they are kept in one setting instead of a table of their own.
module HulasSprints
  NAME = 'hulas_sprints'.freeze

  module_function

  # Not from the settings cache, because other processes may have changed it just now.
  def all
    Setting.find_by!(name: NAME).state_current['value'] || []
  end

  def find(id)
    all.find { |sprint| sprint['id'] == id.to_i } || raise(Exceptions::UnprocessableContent, __('This sprint does not exist any more.'))
  end

  def active
    all.find { |sprint| sprint['status'] == 'active' }
  end

  def change
    Setting.transaction do
      list   = Setting.lock.find_by!(name: NAME).state_current['value'].deep_dup || []
      result = yield list
      Setting.set(NAME, list)
      result
    end
  end

  def update(id, status: nil)
    change do |list|
      sprint = list.find { |item| item['id'] == id.to_i }
      raise Exceptions::UnprocessableContent, __('Somebody else changed this sprint. Please try again.') if !sprint || (status && sprint['status'] != status)

      yield sprint, list
      sprint
    end
  end

  def tickets(sprint)
    Ticket.where(sprint_number: sprint['id']).where.not(state_id: Ticket::State.by_category_ids(:merged)).includes(state: :state_type).to_a
  end

  # Without emails, because planning does not change the ticket for anybody.
  def assign(tickets, number, user)
    UserInfo.with_user_id(user.id) do
      Transaction.execute(reset_user_id: false, disable_notification: true, interface_handle: 'application_server') do
        tickets.each { |ticket| ticket.update!(sprint_number: number) }
      end
    end
  end

  def start(id)
    update(id, status: 'planned') do |sprint, list|
      raise Exceptions::UnprocessableContent, __('Please complete the running sprint first.') if list.any? { |item| item['status'] == 'active' }

      planned = tickets(sprint)
      raise Exceptions::UnprocessableContent, __('Please add tickets to the sprint first.') if planned.empty?

      sprint.merge!('status' => 'active', 'started_at' => Time.current.iso8601, 'planned_ids' => planned.map(&:id))
    end
  end

  def complete(id, next_id, notes, user)
    sprint = find(id)
    target = next_id.present? ? find(next_id) : nil
    raise Exceptions::UnprocessableContent, __('Please choose a sprint that has not started yet.') if target && target['status'] != 'planned'

    update(id, status: 'active') do |item|
      result = numbers(item)
      open   = tickets(item).reject { |ticket| HulasBoard.closed_at(ticket) }
      assign(open, target&.dig('id'), user)
      item.merge!('status' => 'done', 'done_at' => Time.current.iso8601, 'result' => result, 'notes' => notes)
    end
    sprint
  end

  # Once completed, the numbers stay as they were, because open tickets move on to another sprint.
  def numbers(sprint)
    return sprint['result'] if sprint['result']

    all     = tickets(sprint)
    done    = all.select { |ticket| HulasBoard.closed_at(ticket) }
    planned = sprint['planned_ids'] || []
    sum     = ->(list) { list.sum { |ticket| HulasBoard.points(ticket) } }
    {
      'tickets' => all.size, 'done' => done.size, 'points' => sum.call(all), 'done_points' => sum.call(done),
      'added' => sprint['status'] == 'active' ? all.count { |ticket| planned.exclude?(ticket.id) } : 0,
      'days' => sprint['status'] == 'active' ? burndown(sprint, all) : []
    }
  end

  # The work left at the end of each day, next to an even pace on working days.
  def burndown(sprint, tickets)
    first  = zone.parse(sprint['started_at']).to_date
    last   = [Date.iso8601(sprint['to']), first].max
    today  = zone.today
    added  = added_at(sprint, tickets)
    work   = (first..last).select { |day| HulasReports.working_day?(day) }
    total  = tickets.select { |ticket| added[ticket.id].nil? }.sum { |ticket| HulasBoard.points(ticket) }
    (first..[last, today].max).map do |day|
      { 'day' => day.iso8601, 'pace' => pace(total, work, day), 'left' => (left(tickets, added, day) if day <= today) }
    end
  end

  def pace(total, work, day)
    return 0 if work.empty?

    (total * (1 - (work.count { |item| item <= day } / work.size.to_f))).round(1)
  end

  def left(tickets, added, day)
    evening = zone.local(day.year, day.month, day.day).end_of_day
    tickets.sum do |ticket|
      closed = HulasBoard.closed_at(ticket)
      (added[ticket.id] && added[ticket.id] > evening) || (closed && closed <= evening) ? 0 : HulasBoard.points(ticket)
    end
  end

  # Only tickets that came in after the start.
  def added_at(sprint, tickets)
    late = tickets.reject { |ticket| sprint['planned_ids'].include?(ticket.id) }
    HulasBoard.changes(late, 'sprint_number').where(value_to: sprint['id'].to_s).group(:o_id).maximum(:created_at)
  end

  def zone
    Time.find_zone(Setting.get('timezone_default').presence || 'UTC')
  end
end

Rails.application.config.to_prepare do
  Ticket.include(HulasBoard::TicketChanges)
end
