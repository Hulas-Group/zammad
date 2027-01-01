# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# What the scrum master does: plan, start and complete sprints.
class HulasSprintsController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  NOTES = %w[good better next].freeze

  # POST /api/v1/hulas/sprints
  def create
    values = details
    sprint = HulasSprints.change do |list|
      item = { 'id' => (list.pluck('id').max || 0) + 1, 'status' => 'planned', **values }
      list.push(item)
      item
    end
    render json: sprint
  end

  # PUT /api/v1/hulas/sprints/:id
  def update
    values = details
    render json: HulasSprints.update(params[:id]) { |sprint|
      raise Exceptions::UnprocessableContent, __('This sprint is already completed.') if sprint['status'] == 'done'

      sprint.merge!(values)
    }
  end

  # POST /api/v1/hulas/sprints/:id/start
  def start
    render json: HulasSprints.start(params[:id])
  end

  # POST /api/v1/hulas/sprints/:id/complete
  def complete
    notes = NOTES.index_with { |name| params[name].to_s.strip.first(2000) }
    render json: HulasSprints.complete(params[:id], params[:next_id], notes, current_user)
  end

  # DELETE /api/v1/hulas/sprints/:id
  def destroy
    HulasSprints.update(params[:id], status: 'planned') do |sprint, list|
      HulasSprints.assign(HulasSprints.tickets(sprint), nil, current_user)
      list.delete(sprint)
    end
    render json: { ok: true }
  end

  private

  def details
    name = params[:name].to_s.strip.first(80)
    raise Exceptions::UnprocessableContent, __('Please enter a name.') if name.blank?

    from, to = [params[:from], params[:to]].map { |value| Date.iso8601(value.to_s) }
    raise Exceptions::UnprocessableContent, __('The end must be after the start, and at most 8 weeks later.') if !(to - from).between?(1, 56)

    { 'name' => name, 'goal' => params[:goal].to_s.strip.first(300), 'from' => from.iso8601, 'to' => to.iso8601 }
  rescue Date::Error
    raise Exceptions::UnprocessableContent, __('Please enter a valid date.')
  end
end
