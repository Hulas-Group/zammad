# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# The IT side: send a ticket to a vendor, write to them, and check the fix.
class HulasHandoverController < ApplicationController
  include HulasVendorMessages

  prepend_before_action :authenticate_and_authorize!

  MAIL = {
    'sent'     => '%s sent you a ticket:',
    'message'  => 'New message from %s:',
    'returned' => '%s checked your fix. It is not solved yet:',
    'accepted' => '%s checked your fix. It works. Thank you.',
    'recalled' => '%s took the ticket back. You do not need to do anything.',
  }.freeze
  TURNS = %w[sent fixed returned].freeze

  # GET /api/v1/hulas/handover/:id
  def show
    render json: overview(ticket)
  end

  # POST /api/v1/hulas/handover/:id
  def update
    event = params[:event].to_s
    raise Exceptions::UnprocessableContent, __('This action does not exist.') if !MAIL.key?(event)

    company_id = event == 'sent' ? company.id : ticket.vendor_org
    HulasVendor.act(ticket, event, user: current_user, text: text(event), files: files_param, company_id: company_id, shared_id: shared_id(event), person_id: person_id(event))
    mailed = HulasVendorMail.tell_vendor(ticket, company_id, mail_text(event))
    render json: overview(ticket.reload).merge(mailed: mailed)
  end

  private

  def ticket
    @ticket ||= Ticket.find(params[:id]).tap do |found|
      raise Exceptions::UnprocessableContent, __('The setup for vendors has not run yet.') if !HulasVendor.ready?
      raise Exceptions::Forbidden, __('Not authorized') if !TicketPolicy.new(current_user, found).agent_update_access?
    end
  end

  def company
    HulasVendor.companies.find_by(id: params[:company_id]) || raise(Exceptions::UnprocessableContent, __('Please choose a vendor.'))
  end

  def person_id(event)
    return if event != 'sent' || params[:person_id].blank?

    HulasVendor.people(company.id).find_by(id: params[:person_id])&.id || raise(Exceptions::UnprocessableContent, __('This person does not work for the vendor.'))
  end

  def text(event)
    text_param({ 'accepted' => 'The fix works.', 'recalled' => 'IT took the ticket back.' }[event])
  end

  def shared_id(event)
    return if event != 'sent' || params[:share_first].to_s != 'true'

    ticket.articles.find { |article| !article.internal }&.id
  end

  def mail_text(event)
    lead = format(MAIL[event], current_user.fullname)
    %w[accepted recalled].include?(event) ? lead : "#{lead}\n\n#{text(event)}"
  end

  def overview(ticket)
    events = HulasVendor.events(ticket)
    turns  = events.select { |article| TURNS.include?(article.preferences['hulas_vendor']['event']) }
    {
      step:      ticket.vendor_step.to_s,
      company:   Organization.find_by(id: ticket.vendor_org)&.name,
      person:    HulasVendor.person(ticket, ticket.vendor_org)&.fullname,
      since:     turns.last&.created_at,
      returned:  events.count { |article| article.preferences['hulas_vendor']['event'] == 'returned' },
      companies: HulasVendor.companies.map { |company| { value: company.id, label: company.name, people: HulasVendor.people(company.id).map { |user| { value: user.id, label: user.fullname } } } },
    }
  end
end
