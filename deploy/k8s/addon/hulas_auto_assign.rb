# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Finds the topic of a new ticket and the IT person for it, by the table under System settings > Ticket rules.
# Without a person in the table, the one with the fewest open tickets gets it.
module HulasAutoAssign
  SETTING = 'hulas_ticket_rules'.freeze
  FLAG    = 'hulas_assigned'.freeze

  def self.rules
    Setting.known?(SETTING) ? Array(Setting.get(SETTING)).map(&:with_indifferent_access) : []
  end

  # The first row with one of its words in the ticket. Whole words only, so "sap" is not found in "asap".
  def self.match(subject, text)
    rules.find do |rule|
      places = rule[:subject_only] ? [subject] : [subject, text]
      rule[:words].any? do |word|
        pattern = %r{(?<![[:alnum:]])#{Regexp.escape(word).gsub('\ ', '\s+')}(?![[:alnum:]])}i
        places.any? { |place| place.to_s.match?(pattern) }
      end
    end
  end

  def self.agents(group_id)
    User.group_access(group_id, 'full').select { |user| user.active && !user.out_of_office? }
  end

  module Owner
    extend ActiveSupport::Concern

    included do
      before_create :assign_hulas_owner
    end

    def hulas_owner
      agents = HulasAutoAssign.agents(group_id)
      rule   = HulasAutoAssign.rules.find { |row| row[:topic] == try(:help_topic) }
      chosen = rule && agents.find { |user| user.id == rule[:owner_id] }
      return chosen if chosen

      staff  = agents.reject { |user| user.role?('Admin') }
      agents = staff if staff.any?
      owned  = Ticket.where(owner_id: agents.map(&:id)).where.not(id: id)
      open   = owned.where(state_id: Ticket::State.by_category_ids(:work_on)).group(:owner_id).count
      latest = owned.group(:owner_id).maximum(:id)
      agents.min_by { |user| [open[user.id] || 0, latest[user.id] || 0] }
    end

    def take_hulas_topic(topic)
      self.help_topic = topic
      self.owner_id   = hulas_owner&.id || owner_id if preferences[FLAG]
      save!
    end

    private

    def assign_hulas_owner
      return if owner_id.present? && owner_id != 1
      return if Setting.get('import_mode') || BulkImportInfo.enabled?
      return if Ticket::State.by_category_ids(:closed).include?(state_id)

      agent = hulas_owner
      return if !agent

      self.owner_id     = agent.id
      preferences[FLAG] = true
    rescue => e
      # A ticket without an owner is better than a lost ticket.
      Rails.logger.error "Could not assign a new ticket: #{e.message}"
    end
  end

  # The text arrives after the ticket, with its first message.
  module Topic
    extend ActiveSupport::Concern

    included do
      after_create :find_hulas_topic
    end

    private

    def find_hulas_topic
      return if Setting.get('import_mode') || BulkImportInfo.enabled?
      return if !ticket.has_attribute?(:help_topic) || ticket.help_topic.present?
      return if Ticket::Article.where(ticket_id: ticket_id).where.not(id: id).exists?

      rule = HulasAutoAssign.match(ticket.title, hulas_text)
      ticket.take_hulas_topic(rule[:topic]) if rule
    rescue => e
      Rails.logger.error "Could not find the topic of a new ticket: #{e.message}"
    end

    def hulas_text
      content_type.to_s.include?('html') ? body.to_s.html2text : body
    end
  end
end

Rails.application.config.to_prepare do
  Ticket.include(HulasAutoAssign::Owner)
  Ticket::Article.include(HulasAutoAssign::Topic)
end
