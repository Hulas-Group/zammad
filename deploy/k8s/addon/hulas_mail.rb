# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Keeps all emails about a ticket in one conversation and sends every email from the support mailbox.
module HulasMail
  LINK_DAYS = 30

  def self.support_address
    Group.where(active: true).where.not(email_address_id: nil).reorder(:id).filter_map(&:email_address).find { |address| address.channel&.active }
  end

  def self.site
    "#{Setting.get('http_type')}://#{Setting.get('fqdn')}"
  end

  # Rails' own key is the same in every Zammad, so links are signed with this installation's secret.
  def self.verifier
    ActiveSupport::MessageVerifier.new("hulas-solved-#{Setting.get('application_secret')}", digest: 'SHA256', serializer: JSON, url_safe: true)
  end

  def self.solved_token(ticket)
    verifier.generate([ticket.id, ticket.last_close_at.to_i], expires_in: LINK_DAYS.days)
  end

  # The ticket of a link, as long as it was not reopened since that email.
  def self.solved_ticket(token)
    id, closed_at = verifier.verified(token)
    ticket = Ticket.find_by(id: id)
    ticket if ticket && ticket.state.state_type.name == 'closed' && ticket.last_close_at.to_i == closed_at
  end

  # Mail programs start a new conversation when the subject changes or the parent is missing.
  module Conversation
    extend ActiveSupport::Concern

    included do
      before_create :continue_conversation
    end

    private

    def continue_conversation
      return if type&.name != 'email' || !hulas_reply?

      emails = Ticket::Article.where(ticket_id: ticket_id, type_id: type_id).where.not(message_id: [nil, '']).reorder(:id)
      return if emails.none?

      self.in_reply_to = emails.last.message_id if in_reply_to.blank?
      self.subject     = ticket.subject_clean(emails.first.subject.presence || ticket.title)
      preferences['subtype'] = 'reply'
    end

    def hulas_reply?
      sender&.name == 'System' || (sender&.name == 'Agent' && preferences['subtype'] == 'reply')
    end
  end

  module SolvedLink
    def solved_link
      "#{HulasMail.site}/hulas/solved/#{HulasMail.solved_token(self)}"
    end
  end

  StaffSubject = Struct.new(:ticket) do
    def subject_build(_subject)
      "[#{Setting.get('ticket_hook')}#{ticket.number}] #{ticket.title}"
    end
  end

  # Zammad sends emails to IT staff and password emails through a separate mail server, which is not
  # set up here.
  module FromSupportMailbox
    def deliver(data)
      address = HulasMail.support_address
      return super if !address || data[:recipient][:email].blank?

      address.channel.deliver(
        {
          from:         Channel::EmailBuild.recipient_line(Setting.get('product_name'), address.email),
          to:           data[:recipient][:email],
          subject:      data[:subject],
          message_id:   data[:message_id],
          in_reply_to:  data[:references]&.last,
          references:   data[:references],
          body:         data[:body],
          content_type: data[:content_type] || 'text/plain',
          attachments:  data[:attachments],
        },
        true,
      )
    end

    def notification(data)
      return super if !data[:main_object].is_a?(Ticket)

      super(data.merge(main_object: StaffSubject.new(data[:main_object])))
    end
  end
end

Rails.application.config.to_prepare do
  Ticket.include(HulasMail::SolvedLink)
  Ticket::Article.include(HulasMail::Conversation)
  NotificationFactory::Mailer.singleton_class.prepend(HulasMail::FromSupportMailbox)

  readable = NotificationFactory::Renderer::ObjectAccess::MODELS['Ticket']
  readable.push('solved_link') if readable.exclude?('solved_link')
end
