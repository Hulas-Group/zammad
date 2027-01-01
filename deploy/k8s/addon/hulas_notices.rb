# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Notifications in the browser. Zammad has them for IT only and says "updated" for everything. This adds what
# happened, and notifications for staff about their own tickets and for vendors about tickets sent to them.
module HulasNotices
  LIMIT = 50

  module_function

  def kind(type, changes, article)
    return 'created' if type == 'create'

    changes ||= {}
    before, after = Array(changes['state_id']).map { |id| Ticket::State.lookup(id: id)&.state_type&.name }
    return { 'closed' => 'solved', 'pending reminder' => 'waiting' }[after] if ['closed', 'pending reminder'].include?(after)
    return 'reopened' if before == 'closed'
    return 'assigned' if Array(changes['owner_id']).last.to_i > 1
    return article.internal ? 'note' : 'reply' if article

    'started' if before == 'new'
  end

  def tell(user, ticket, kind, actor_id)
    OnlineNotification.add(type: 'update', object: 'Ticket', o_id: ticket.id, seen: false, user_id: user.id, created_by_id: actor_id, meta: { 'hulas' => kind })
  end

  def tell_customer(ticket, kind, actor_id)
    customer = ticket.customer
    return if kind.nil? || kind == 'note' || customer.id == actor_id
    return if !customer.active || !customer.permissions?('ticket.customer') || customer.permissions?('ticket.agent')

    tell(customer, ticket, kind, actor_id)
  end

  # Notifications of somebody who is not IT, for the tickets this person may still open.
  def list(user)
    tickets = HulasVendor.vendor?(user) ? HulasVendor.tickets(user) : TicketPolicy::ReadScope.new(user).resolve
    own(user).where(o_id: tickets.reorder(nil).select(:id)).reorder(id: :desc).limit(LIMIT).select { |item| item.meta['hulas'] }
  end

  def own(user)
    OnlineNotification.where(user_id: user.id, object_lookup_id: ObjectLookup.by_name('Ticket'))
  end

  module Sender
    def perform
      super
    ensure
      tell_hulas_customer
    end

    private

    def hulas_kind
      HulasNotices.kind(@item[:type], @item[:changes], article)
    end

    def tell_hulas_customer
      return if Setting.get('import_mode') || %w[create update].exclude?(@item[:type]) || %w[Ticket Ticket::Article].exclude?(@item[:object]) || !ticket

      HulasNotices.tell_customer(ticket, hulas_kind, @item[:user_id] || 1)
    rescue => e
      Rails.logger.error "Could not notify the customer of ticket #{ticket&.id}: #{e.message}"
    end

    def send_to_single_recipient_online(user, ticket, article)
      super
      return if %w[create update].exclude?(@item[:type])

      HulasNotices.own(user).where(o_id: ticket.id).reorder(id: :desc).first
        &.update_columns(meta: { 'hulas' => hulas_kind }.compact) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end

Rails.application.config.to_prepare do
  Transaction::Notification.prepend(HulasNotices::Sender)
end
