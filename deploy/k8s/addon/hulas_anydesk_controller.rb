# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class HulasAnydeskController < ApplicationController
  prepend_before_action :authenticate_and_authorize!

  # PUT /api/v1/hulas/anydesk
  def update
    raise Exceptions::UnprocessableContent, __('The setup for AnyDesk has not run yet.') if !HulasAnydesk.ready?

    person.update!(anydesk_id: params[:anydesk_id].to_s)
    render json: { anydesk_id: person.anydesk_id }
  end

  private

  # Everybody enters their own ID. IT can also do it for the person who asked.
  def person
    @person ||= params[:ticket_id].present? ? customer : User.find(current_user.id)
  end

  def customer
    ticket = Ticket.find(params[:ticket_id])
    raise Exceptions::Forbidden, __('Not authorized') if !TicketPolicy.new(current_user, ticket).agent_update_access?

    ticket.customer
  end
end
