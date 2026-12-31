# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Gives every new ticket without an owner to the IT person with the fewest open tickets.
module HulasAutoAssign
  extend ActiveSupport::Concern

  included do
    before_create :assign_least_busy_agent
  end

  private

  def assign_least_busy_agent
    return if owner_id.present? && owner_id != 1
    return if Setting.get('import_mode') || BulkImportInfo.enabled?
    return if Ticket::State.by_category_ids(:closed).include?(state_id)

    agent = least_busy_agent
    self.owner_id = agent.id if agent
  rescue => e
    # A ticket without an owner is better than a lost ticket.
    Rails.logger.error "Could not assign a new ticket: #{e.message}"
  end

  def least_busy_agent
    agents = User.group_access(group_id, 'full').select { |user| user.active && !user.out_of_office? }
    staff  = agents.reject { |user| user.role?('Admin') }
    agents = staff if staff.any?

    owned  = Ticket.where(owner_id: agents.map(&:id))
    open   = owned.where(state_id: Ticket::State.by_category_ids(:work_on)).group(:owner_id).count
    latest = owned.group(:owner_id).maximum(:id)
    agents.min_by { |user| [open[user.id] || 0, latest[user.id] || 0] }
  end
end

Rails.application.config.to_prepare do
  Ticket.include(HulasAutoAssign)
end
