# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class HulasTicketRulesController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  # GET /api/v1/hulas/ticket_rules
  def show
    render json: { rules: HulasAutoAssign.rules, topics: topics, people: people }
  end

  # PUT /api/v1/hulas/ticket_rules
  def update
    Setting.set(HulasAutoAssign::SETTING, Array(params[:rules]).map { |rule| clean(rule) })
    show
  end

  private

  def topics
    options = ObjectManager::Attribute.get(object: 'Ticket', name: 'help_topic')&.data_option&.dig(:options) || {}
    options.map { |value, label| { value: value, label: label } }
  end

  def people
    @people ||= Group.where(active: true).flat_map { |group| User.group_access(group.id, 'full').to_a }
      .select(&:active).uniq.sort_by(&:fullname).map { |user| { value: user.id, label: user.fullname } }
  end

  def clean(rule)
    words = rule[:words].to_s.split(%r{[,\n]}).map(&:squish).compact_blank.uniq(&:downcase)
    owner = rule[:owner_id].presence&.to_i
    raise Exceptions::UnprocessableContent, __('Please choose a topic in every row.') if topics.none? { |topic| topic[:value] == rule[:topic] }
    raise Exceptions::UnprocessableContent, __('This person cannot work on tickets.') if owner && people.none? { |person| person[:value] == owner }

    { 'topic' => rule[:topic].to_s, 'words' => words, 'subject_only' => rule[:subject_only].to_s == 'true', 'owner_id' => owner }
  end
end
