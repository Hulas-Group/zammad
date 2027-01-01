# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# The vendor side. Every ticket comes from HulasVendor.tickets, which only holds those sent to the vendor's company.
class HulasVendorTicketsController < ApplicationController
  include HulasVendorMessages

  prepend_before_action :authenticate_and_authorize!

  DONE_LIMIT = 50

  # GET /api/v1/hulas/vendor/tickets
  def index
    tickets = HulasVendor.tickets(current_user).includes(:priority).reorder(updated_at: :desc)
    shown   = tickets.where(vendor_step: HulasVendor::ACTIVE).to_a + tickets.where(vendor_step: 'done').limit(DONE_LIMIT).to_a
    render json: { company: current_user.organization&.name, tickets: shown.map { |item| row(item) } }
  end

  # GET /api/v1/hulas/vendor/tickets/:id
  def show
    render json: row(ticket).merge(messages: HulasVendor.messages(ticket, current_user.organization_id).map { |article| message(article) })
  end

  # POST /api/v1/hulas/vendor/tickets/:id
  def update
    event = params[:fixed].to_s == 'true' ? 'fixed' : 'message'
    text  = text_param
    HulasVendor.act(ticket, event, user: current_user, text: text, files: files_param)
    lead   = event == 'fixed' ? '%s says this is fixed. Please check it:' : 'New message from %s:'
    mailed = HulasVendorMail.tell_it(ticket, current_user, "#{format(lead, "#{current_user.fullname} (#{current_user.organization.name})")}\n\n#{text}")
    ticket.reload
    render json: row(ticket).merge(mailed: mailed, messages: HulasVendor.messages(ticket, current_user.organization_id).map { |article| message(article) })
  end

  # GET /api/v1/hulas/vendor/tickets/:id/files/:file_id
  def file
    files = HulasVendor.messages(ticket, current_user.organization_id).flat_map { |article| article.attachments.to_a }
    found = files.find { |item| item.id == params[:file_id].to_i } || raise(ActiveRecord::RecordNotFound)
    type  = mime(found)
    shown = HulasVendorMessages::INLINE.include?(type)

    response.headers['X-Content-Type-Options'] = 'nosniff'
    send_data found.content, filename: found.filename, type: shown ? type : 'application/octet-stream', disposition: shown ? 'inline' : 'attachment'
  end

  private

  def ticket
    @ticket ||= HulasVendor.tickets(current_user).find(params[:id])
  end

  def label(name, value)
    options = ObjectManager::Attribute.get(object: 'Ticket', name: name)&.data_option&.dig(:options) || {}
    options[value] || value
  end

  def row(item)
    {
      id:         item.id,
      number:     item.number,
      title:      item.title,
      step:       item.vendor_step,
      person:     HulasVendor.person(item, current_user.organization_id)&.fullname,
      topic:      %w[help_topic sap_area].filter_map { |name| label(name, item.try(name)).presence }.join(', '),
      severity:   item.priority.name.sub(%r{\A\d+\s+}, '').capitalize,
      stuck:      item.try(:can_work) == 'no' && item.vendor_step != 'done',
      updated_at: HulasVendor.events(item, current_user.organization_id).last&.created_at,
    }
  end

  def message(article)
    data  = article.preferences['hulas_vendor'] || {}
    files = article.attachments.to_a
    {
      id:         article.id,
      event:      data['event'] || 'original',
      by_vendor:  data['by_vendor'] == true,
      name:       data['event'] ? User.lookup(id: article.created_by_id)&.fullname : nil,
      html:       html(article, files),
      created_at: article.created_at,
      files:      files.reject { |item| article.body.include?("cid:#{content_id(item)}") || item.preferences['original-format'] }.map { |item| { name: item.filename, url: url(item), image: HulasVendorMessages::INLINE.include?(mime(item)) } },
    }
  end

  # Zammad cleans HTML when it stores a message. Pictures in the text go through this controller.
  def html(article, files)
    return ERB::Util.html_escape(article.body).gsub("\n", '<br>') if article.content_type.to_s.exclude?('html')

    files.reduce(article.body) { |body, item| content_id(item) ? body.gsub("cid:#{content_id(item)}", url(item)) : body }
  end

  def content_id(item)
    (item.preferences['Content-ID'] || item.preferences['content_id'])&.delete('<>')
  end

  def mime(item)
    (item.preferences['Mime-Type'] || item.preferences['Content-Type']).to_s.split(';').first.to_s.downcase
  end

  def url(item)
    "#{Rails.configuration.api_path}/hulas/vendor/tickets/#{ticket.id}/files/#{item.id}"
  end
end
