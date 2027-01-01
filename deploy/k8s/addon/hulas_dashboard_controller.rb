# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class HulasDashboardController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  MAX_DAYS   = 731
  LIST_LIMIT = 12
  FIELDS     = %w[help_topic sap_area can_work].freeze

  # GET /api/v1/hulas/dashboard
  def show
    Time.use_zone(Setting.get('timezone_default').presence || 'UTC') do
      from, to = dates
      range    = from.beginning_of_day..to.end_of_day
      previous = (range.begin - (to - from + 1).to_i.days)...range.begin

      render json: {
        from:     from,
        to:       to,
        options:  options,
        now:      now_counts,
        period:   period(range),
        previous: period(previous),
        series:   series(range, from, to),
        severity: severity(range),
        topics:   by_field('help_topic', range),
        areas:    by_field('sap_area', range),
        team:     team(range),
        vendors:  HulasVendorStats.numbers(tickets, range),
        list:     list,
      }
    end
  end

  private

  def dates
    to   = parse_date(params[:to])
    from = parse_date(params[:from])
    raise Exceptions::UnprocessableContent, __('The start date must be before the end date.') if from > to
    raise Exceptions::UnprocessableContent, __('The date range is too long.') if (to - from) > MAX_DAYS

    [from, to]
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    raise Exceptions::UnprocessableContent, __('Please enter a valid date.')
  end

  def fields
    @fields ||= FIELDS & Ticket.column_names
  end

  def tickets
    @tickets ||= begin
      scope = TicketPolicy::ReadScope.new(current_user).resolve
      scope = scope.where.not(state_id: Ticket::State.by_category_ids(:merged))
      scope = scope.where(priority_id: params[:priority_id].to_i) if params[:priority_id].present?
      scope = scope.where(help_topic: params[:help_topic].to_s) if params[:help_topic].present? && fields.include?('help_topic')
      scope
    end
  end

  def open_tickets
    tickets.where(state_id: Ticket::State.by_category_ids(:open))
  end

  def solved_tickets(range)
    tickets
      .where(state_id: Ticket::State.by_category_ids(:closed))
      .where('COALESCE(tickets.last_close_at, tickets.close_at) BETWEEN ? AND ?', range.begin, range.end)
  end

  def now_counts
    {
      open:       open_tickets.count,
      unassigned: open_tickets.where(owner_id: 1).count,
      mine:       open_tickets.where(owner_id: current_user.id).count,
      stuck:      fields.include?('can_work') ? open_tickets.where(can_work: 'no').count : 0,
      oldest_at:  open_tickets.minimum(:created_at),
    }
  end

  def period(range)
    solved = solved_tickets(range).pluck(:created_at, Arel.sql('COALESCE(tickets.last_close_at, tickets.close_at)'))

    {
      created:       tickets.where(created_at: range).count,
      solved:        solved.size,
      reply_minutes: median(reply_times(range)),
      solve_minutes: median(solved.map { |created, closed| (closed - created) / 60 }),
    }
  end

  # Zammad only fills first_response_at when an SLA exists.
  def reply_times(range)
    agent = Ticket::Article::Sender.find_by!(name: 'Agent').id

    tickets
      .where(created_at: range)
      .where.not(create_article_sender_id: agent)
      .joins(:articles)
      .where(ticket_articles: { sender_id: agent, internal: false })
      .group('tickets.id', 'tickets.created_at')
      .pluck('tickets.created_at', Arel.sql('MIN(ticket_articles.created_at)'))
      .map { |created, replied| (replied - created) / 60 }
  end

  def median(values)
    return if values.empty?

    sorted = values.sort
    middle = sorted.size / 2
    (sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0).round
  end

  def series(range, from, to)
    unit    = unit_for((to - from).to_i + 1)
    created = tickets.where(created_at: range).pluck(:created_at)
    solved  = solved_tickets(range).pluck(Arel.sql('COALESCE(tickets.last_close_at, tickets.close_at)'))
    start   = ->(time) { time.in_time_zone.public_send(:"beginning_of_#{unit}") }
    created = created.map(&start).tally
    solved  = solved.map(&start).tally

    buckets = []
    bucket  = start.call(range.begin)
    while bucket <= range.end
      buckets.push({ at: bucket.iso8601, created: created[bucket] || 0, solved: solved[bucket] || 0 })
      bucket += 1.public_send(unit)
    end

    { unit: unit, buckets: buckets }
  end

  def unit_for(days)
    return :hour if days == 1
    return :day if days <= 31
    return :week if days <= 183

    :month
  end

  def severity(range)
    counts = tickets.where(created_at: range).group(:priority_id).count
    priorities.reverse.map { |priority| priority.merge(count: counts[priority[:value]] || 0) }
  end

  def priorities
    @priorities ||= Ticket::Priority.where(active: true).reorder(:name).map do |priority|
      { value: priority.id, label: priority.name.sub(%r{\A\d+\s+}, '').capitalize }
    end
  end

  def by_field(name, range)
    return [] if fields.exclude?(name)

    counts = tickets.where(created_at: range).where.not(name => [nil, '']).group(name).count
    counts.map { |value, count| { value: value, label: labels(name)[value] || value, count: count } }.sort_by { |row| [-row[:count], row[:label]] }
  end

  def labels(name)
    @labels       ||= {}
    @labels[name] ||= ObjectManager::Attribute.get(object: 'Ticket', name: name)&.data_option&.dig(:options) || {}
  end

  def team(range)
    open   = open_tickets.group(:owner_id).count
    solved = solved_tickets(range).group(:owner_id).count
    agents = current_user.group_ids_access('read').flat_map { |id| User.group_access(id, 'full') }.uniq.select(&:active)

    agents.map { |user| { name: user.fullname, open: open[user.id] || 0, solved: solved[user.id] || 0 } }
      .sort_by { |row| [-row[:open], row[:name]] }
  end

  def options
    {
      severity: priorities.reverse,
      topics:   fields.include?('help_topic') ? labels('help_topic').map { |value, label| { value: value, label: label } } : [],
    }
  end

  def list
    stuck_first = fields.include?('can_work') ? "CASE WHEN tickets.can_work = 'no' THEN 0 ELSE 1 END, " : ''

    open_tickets
      .joins(:priority)
      .includes(:customer, :owner, :state, :priority)
      .reorder(Arel.sql("#{stuck_first}ticket_priorities.name DESC, tickets.created_at ASC"))
      .limit(LIST_LIMIT)
      .map { |ticket| row(ticket) }
  end

  def row(ticket)
    {
      id:         ticket.id,
      number:     ticket.number,
      title:      ticket.title,
      customer:   ticket.customer.fullname,
      owner:      ticket.owner_id == 1 ? nil : ticket.owner.fullname,
      topic:      topic(ticket),
      stuck:      fields.include?('can_work') && ticket.can_work == 'no',
      priority:   priorities.find { |priority| priority[:value] == ticket.priority_id }&.dig(:label),
      created_at: ticket.created_at,
      editable:   TicketPolicy.new(current_user, ticket).update?,
    }
  end

  def topic(ticket)
    %w[help_topic sap_area].filter_map do |name|
      value = fields.include?(name) ? ticket[name].presence : nil
      value && (labels(name)[value] || value)
    end.join(', ')
  end
end
