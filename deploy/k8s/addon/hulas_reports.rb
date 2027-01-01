# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Emails with an overview of the tickets: each morning for IT staff, each week for administrators.
module HulasReports
  CELL = 'padding:6px 14px 6px 0;border-bottom:1px solid #e5e7eb;text-align:left;vertical-align:top'.freeze

  module_function

  def daily
    return if !working_day?

    open = Ticket.where(state_id: Ticket::State.by_category_ids(:open)).reorder(:created_at)
    User.with_permissions('ticket.agent').where(active: true).find_each do |user|
      next if user.out_of_office?

      own = open.where(owner_id: user.id).to_a
      next if own.empty?

      parts = parts(own)
      late  = parts['Overdue'].size
      body  = parts.filter_map { |title, tickets| section(title, tickets) if tickets.any? }.join

      send_to(user, "Your open tickets: #{own.size}#{", #{late} overdue" if late.positive?}", body)
    end
  end

  # Each ticket is in the first part that fits.
  def parts(tickets)
    rules = {
      'Overdue'                     => ->(ticket) { late?(ticket) },
      "Can't work"                  => ->(ticket) { ticket.can_work == 'no' },
      'Blocked'                     => ->(ticket) { ticket.try(:blocked_reason).present? },
      'Check the fix of the vendor' => ->(ticket) { ticket.try(:vendor_step) == 'fixed' },
      'With vendor'                 => ->(ticket) { ticket.try(:vendor_step) == 'sent' },
      'Waiting for staff'           => ->(ticket) { ticket.state.state_type.name.start_with?('pending') },
    }
    found = tickets.group_by { |ticket| rules.find { |_, rule| rule.call(ticket) }&.first || 'To do' }
    ['Overdue', "Can't work", 'Blocked', 'Check the fix of the vendor', 'To do', 'Waiting for staff', 'With vendor'].index_with { |title| found[title] || [] }
  end

  def weekly
    week  = last_week
    total = numbers(week)
    open  = Ticket.where(state_id: Ticket::State.by_category_ids(:open)).reorder(:created_at)

    body = compared(total, numbers((week.begin - 7.days)...week.begin)) + right_now(open)
    body += counted('Topics', 'help_topic', week) + counted('Parts of SAP', 'sap_area', week)
    body += section('Open the longest', open.limit(5).to_a) if open.any?

    User.with_permissions('report').where(active: true).find_each do |user|
      send_to(user, "Helpdesk week: #{total['New tickets']} new, #{total['Solved']} solved", body)
    end
  end

  def last_week
    HulasSprints.zone.now.beginning_of_day.then { |today| (today - 7.days)...today }
  end

  def compared(total, past)
    table(['', 'Last 7 days', '7 days before'], total.map { |label, value| [label, value, past[label]] })
  end

  def right_now(open)
    table(['Right now', ''], [['Open', open.count], ['Not assigned', open.where(owner_id: 1).count], ['Overdue', open.to_a.count { |ticket| late?(ticket) }]])
  end

  def working_day?(day = nil)
    calendar = Calendar.default
    return true if !calendar

    day ||= Time.current.in_time_zone(calendar.timezone).to_date
    calendar.business_hours_to_hash.key?(day.strftime('%a').downcase.to_sym) && calendar.public_holidays_to_array.exclude?(day)
  end

  def late?(ticket)
    ticket.escalation_at.present? && ticket.escalation_at < Time.current
  end

  def numbers(range)
    closed = Ticket.where(state_id: Ticket::State.by_category_ids(:closed)).where(last_close_at: range)
    hours  = closed.pluck(:created_at, :last_close_at).map { |from, to| (to - from) / 3600 }.sort
    {
      'New tickets'           => Ticket.where(created_at: range).count,
      'Solved'                => closed.count,
      'Typical time to solve' => hours.any? ? "#{hours[hours.size / 2].round(1)} hours" : '–',
      'Staff said "solved"'   => closed.where(staff_answer: 'yes').count,
    }
  end

  def counted(title, field, range)
    options = ObjectManager::Attribute.get(object: 'Ticket', name: field)&.data_option&.dig(:options) || {}
    counts  = Ticket.where(created_at: range).where.not(field => [nil, '']).group(field).count
    return '' if counts.empty?

    table([title, 'New'], counts.sort_by { |_, count| -count }.map { |value, count| [options[value] || value, count] })
  end

  def section(title, tickets)
    rows = tickets.map { |ticket| [link(ticket), ticket.customer.fullname, age(ticket)] }
    table([title, 'From', 'Open for'], rows)
  end

  def age(ticket)
    days = ((Time.current - ticket.created_at) / 1.day).floor
    return 'Less than a day' if days.zero?

    "#{days} #{'day'.pluralize(days)}"
  end

  def link(ticket)
    "<a href=\"#{HulasMail.site}/#ticket/zoom/#{ticket.id}\">#{h("##{ticket.number} #{ticket.title}")}</a>".html_safe # rubocop:disable Rails/OutputSafety
  end

  def table(head, rows)
    cells = ->(tag, row) { "<tr>#{row.map { |cell| "<#{tag} style=\"#{CELL}\">#{h(cell)}</#{tag}>" }.join}</tr>" }
    "<table style=\"border-collapse:collapse;margin:0 0 24px\">#{cells.call('th', head)}#{rows.map { |row| cells.call('td', row) }.join}</table>"
  end

  def h(value)
    ERB::Util.html_escape(value)
  end

  # One address that fails must not stop the others, nor make Zammad send all of them again.
  def send_to(user, subject, body)
    return if user.email.blank?

    NotificationFactory::Mailer.deliver(
      recipient: user, subject: subject, content_type: 'text/html',
      body: "<div style=\"font-family:Segoe UI,Arial,sans-serif;font-size:14px\"><p>Hello #{h(user.firstname)},</p>#{body}<p><a href=\"#{HulasMail.site}\">Open the helpdesk</a></p></div>"
    )
  rescue => e
    Rails.logger.error "Could not send the report to user #{user.id}: #{e.message}"
  end
end
