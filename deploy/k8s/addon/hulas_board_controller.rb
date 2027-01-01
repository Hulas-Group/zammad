# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class HulasBoardController < ApplicationController
  prepend_before_action :authenticate_and_authorize!
  before_action :check_setup

  OPEN_LIMIT   = 400
  SOLVED_LIMIT = 40

  # GET /api/v1/hulas/board
  def show
    active = HulasSprints.active
    render json: {
      cards:    cards(active),
      limits:   HulasBoard.limits,
      manager:  HulasBoard.manager?(current_user),
      agents:   agents,
      sprints:  HulasSprints.all.reject { |sprint| sprint['status'] == 'done' }.map { |sprint| sprint.merge('result' => HulasSprints.numbers(sprint)) },
      last_day: last_working_day.iso8601,
    }
  end

  # GET /api/v1/hulas/board/:id
  def preview
    ticket = Ticket.find(params[:id])
    raise Exceptions::Forbidden, __('Not authorized') if !TicketPolicy.new(current_user, ticket).agent_read_access?

    render json: card(ticket).merge(
      since: HulasBoard.since([ticket])[ticket.id], email: ticket.customer.email, phone: ticket.customer.phone.presence || ticket.customer.mobile,
      anydesk: ticket.customer.try(:anydesk_id).to_s,
      steps: Checklist::Item.where(checklist_id: ticket.checklist_id || 0).map { |item| { text: item.text, done: item.checked } },
      **messages(ticket)
    )
  end

  # PUT /api/v1/hulas/board/:id
  def update
    ticket = Ticket.find(params[:id])
    raise Exceptions::Forbidden, __('Not authorized') if !TicketPolicy.new(current_user, ticket).agent_update_access?

    ticket.with_lock do
      HulasBoard.move(ticket, params[:from].to_s, params[:column].to_s, current_user) if params[:column].present?
      change(ticket)
      HulasBoard.ask(ticket, question, current_user) if question && ticket.state_id_changed? && HulasBoard.column(ticket) == 'pending'
      ticket.save!
    end
    plan(ticket) if params.key?(:sprint)
    render json: { ok: true }
  end

  # PUT /api/v1/hulas/board
  def limits
    Setting.set(HulasBoard::LIMITS, HulasBoard::LIMITED.index_with { |name| params[name].to_i.clamp(0, 99) })
    show
  end

  # GET /api/v1/hulas/board/reports
  def reports
    solved = readable.where(state_id: HulasBoard.closed_ids).where('COALESCE(tickets.last_close_at, tickets.close_at) > ?', 90.days.ago)
      .pluck(:created_at, Arel.sql('COALESCE(tickets.last_close_at, tickets.close_at)'))
    times  = solved.map { |from, to| (to - from) / 60 }.sort
    usual  = percentile(times, 0.85)

    render json: {
      solved:  times.size, per_week: (times.size / (90 / 7.0)).round(1),
      typical: percentile(times, 0.5), usual: usual,
      slow:    usual ? slow(usual) : [],
      sprints: HulasSprints.all.select { |sprint| sprint['status'] == 'done' }.last(12).reverse,
    }
  end

  private

  def question
    params[:question].to_s.strip.first(5000).presence
  end

  def check_setup
    raise Exceptions::UnprocessableContent, __('The setup for the board has not run yet.') if !HulasBoard.ready?
  end

  def readable
    TicketPolicy::ReadScope.new(current_user).resolve.where.not(state_id: Ticket::State.by_category_ids(:merged))
  end

  def cards(active)
    loaded = readable.includes(:customer, :owner, :priority, state: :state_type)
    closed = loaded.where(state_id: HulasBoard.closed_ids)
    recent = closed.where('COALESCE(tickets.last_close_at, tickets.close_at) > ?', 7.days.ago).reorder(last_close_at: :desc).limit(SOLVED_LIMIT).to_a
    recent |= closed.where(sprint_number: active['id']).to_a if active
    list   = loaded.where.not(state_id: HulasBoard.closed_ids).reorder(:created_at).limit(OPEN_LIMIT).to_a + recent
    since  = HulasBoard.since(list)
    steps  = checklists(list)
    list.map { |ticket| card(ticket).merge(since: since[ticket.id], checklist: steps[ticket.checklist_id]) }
  end

  def card(ticket)
    {
      id: ticket.id, number: ticket.number, title: ticket.title, column: HulasBoard.column(ticket), vendor_step: ticket.vendor_step,
      customer: ticket.customer.fullname, owner_id: (ticket.owner_id if ticket.owner_id != 1), owner: (ticket.owner.fullname if ticket.owner_id != 1),
      topic: label('help_topic', ticket.help_topic), severity: ticket.priority.name.sub(%r{\A\d+\s+}, '').capitalize,
      stuck: ticket.can_work == 'no', late: HulasReports.late?(ticket), size: ticket.work_size.to_s, sprint: ticket.sprint_number,
      blocked: ticket.blocked_reason.to_s, created_at: ticket.created_at, closed_at: HulasBoard.closed_at(ticket),
      editable: TicketPolicy.new(current_user, ticket).agent_update_access?
    }
  end

  def change(ticket)
    ticket.owner_id       = owner_id(ticket) if params.key?(:owner_id)
    ticket.work_size      = params[:size].to_s if params.key?(:size) && ['', *HulasBoard::POINTS.keys].include?(params[:size].to_s)
    ticket.blocked_reason = params[:blocked].to_s.strip.first(200) if params.key?(:blocked)
  end

  # The first message and the last three.
  def messages(ticket)
    articles = ticket.articles.includes(:sender).reorder(:created_at, :id).reject { |article| article.sender.name == 'System' }
    { hidden: [articles.size - 4, 0].max, messages: (articles.first(1) | articles.last(3)).map { |article| message(article) } }
  end

  def message(article)
    body, files = Ticket::Article.insert_urls(article)
    {
      id:         article.id,
      name:       User.lookup(id: article.origin_by_id || article.created_by_id)&.fullname,
      staff:      article.sender.name == 'Customer',
      internal:   article.internal,
      created_at: article.created_at,
      html:       article.content_type.to_s.include?('html') ? body : ERB::Util.html_escape(article.body).gsub("\n", '<br>'),
      files:      files.reject { |file| file.preferences['original-format'] }
                    .map { |file| { name: file.filename, url: "#{Rails.configuration.api_path}/ticket_attachment/#{article.ticket_id}/#{article.id}/#{file.id}" } },
    }
  end

  def checklists(tickets)
    Checklist::Item.where(checklist_id: tickets.filter_map(&:checklist_id)).group_by(&:checklist_id)
      .transform_values { |items| { done: items.count(&:checked), total: items.size } }
  end

  def label(name, value)
    @labels ||= {}
    @labels[name] ||= ObjectManager::Attribute.get(object: 'Ticket', name: name)&.data_option&.dig(:options) || {}
    value.present? ? @labels[name][value] || value : ''
  end

  def agents
    current_user.group_ids_access('read').flat_map { |id| User.group_access(id, 'full') }.uniq.select(&:active)
      .map { |user| { value: user.id, label: user.fullname } }.sort_by { |user| user[:label] }
  end

  def owner_id(ticket)
    return 1 if params[:owner_id].blank?

    User.group_access(ticket.group_id, 'full').find { |user| user.id == params[:owner_id].to_i && user.active }&.id ||
      raise(Exceptions::UnprocessableContent, __('This person cannot work on this ticket.'))
  end

  def plan(ticket)
    sprint = params[:sprint].present? ? HulasSprints.find(params[:sprint]) : nil
    raise Exceptions::UnprocessableContent, __('This sprint is already completed.') if sprint && sprint['status'] == 'done'

    HulasSprints.assign([ticket], sprint&.dig('id'), current_user)
  end

  def last_working_day
    day = HulasSprints.zone.yesterday
    7.times { HulasReports.working_day?(day) ? break : day -= 1 }
    day
  end

  def percentile(sorted, share)
    sorted[((sorted.size * share).ceil - 1).clamp(0, sorted.size)]&.round
  end

  def slow(usual)
    readable.where.not(state_id: HulasBoard.closed_ids).where(created_at: ...usual.minutes.ago).includes(:owner, :customer, :priority, state: :state_type)
      .reorder(:created_at).limit(15).map { |ticket| card(ticket) }
  end
end
