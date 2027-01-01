# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class HulasNoticesController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  # GET /api/v1/hulas/notices
  def index
    notices = HulasNotices.list(current_user)
    tickets = Ticket.where(id: notices.map(&:o_id)).index_by(&:id)
    render json: notices.map { |item| row(item, tickets[item.o_id]) }
  end

  # PUT /api/v1/hulas/notices
  def update
    notices = HulasNotices.own(current_user).where(seen: false)
    notices = notices.where(o_id: params[:ticket_id].to_i) if params[:ticket_id].present?
    notices.update_all(seen: true, updated_by_id: current_user.id, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    render json: {}
  end

  private

  def row(item, ticket)
    {
      id:         item.id,
      kind:       item.meta['hulas'],
      seen:       item.seen,
      created_at: item.created_at,
      name:       item.created_by_id == 1 ? nil : User.lookup(id: item.created_by_id)&.fullname,
      ticket_id:  ticket.id,
      number:     ticket.number,
      title:      ticket.title,
    }
  end
end
