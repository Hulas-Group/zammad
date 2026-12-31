# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# "Was this solved?" from the email about a solved ticket. The signed link replaces a sign-in.
class HulasSolvedController < ApplicationController
  skip_before_action :verify_csrf_token

  MAX_TEXT = 5000

  # Opening the link changes nothing, because mail scanners open links too.
  def show
    ticket = HulasMail.solved_ticket(params[:token])
    return page('This link is no longer valid', '<p>The request is open again, or the link is too old. Reply to the email if you still need help.</p>') if !ticket

    page('Was this solved?', <<~HTML)
      <p>#{h("Ticket #{ticket.number}: #{ticket.title}")}</p>
      <form method="post">
        <button name="answer" value="yes">Yes, it is solved</button>
        <label for="text">Not solved? Tell us what still happens.</label>
        <textarea id="text" name="text" rows="4" maxlength="#{MAX_TEXT}"></textarea>
        <button name="answer" value="no" class="second">No, open it again</button>
      </form>
    HTML
  end

  def update
    ticket = HulasMail.solved_ticket(params[:token])
    return show if !ticket || %w[yes no].exclude?(params[:answer])

    UserInfo.with_user_id(ticket.customer_id) do
      Transaction.execute(reset_user_id: false) { params[:answer] == 'yes' ? confirm(ticket) : reopen(ticket) }
    end
    return page('Thank you', '<p>Good to hear that it works again.</p>') if params[:answer] == 'yes'

    page('Your request is open again', '<p>We will look at it and answer by email.</p>')
  end

  private

  def confirm(ticket)
    ticket.update!(staff_answer: 'yes')
  end

  def reopen(ticket)
    text = params[:text].to_s.strip.first(MAX_TEXT)
    ticket.update!(staff_answer: 'no', state: Ticket::State.find_by!(name: 'open'))
    Ticket::Article.create!(
      ticket_id: ticket.id, content_type: 'text/plain', internal: false,
      body:      text.presence || 'This is not solved yet.',
      from:      ticket.customer.fullname,
      type:      Ticket::Article::Type.find_by!(name: 'web'),
      sender:    Ticket::Article::Sender.find_by!(name: 'Customer')
    )
  end

  def h(value)
    ERB::Util.html_escape(value)
  end

  def page(title, content)
    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['X-Robots-Tag']    = 'noindex'
    response.headers['Cache-Control']   = 'no-store'
    render html: <<~HTML.html_safe # rubocop:disable Rails/OutputSafety
      <!DOCTYPE html>
      <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>#{title}</title>
      <link rel="stylesheet" href="/assets/hulas/solved.css"></head>
      <body><main><img src="/assets/hulas/hulas-logo.png" alt="Hulas Group"><h1>#{title}</h1>#{content}</main></body></html>
    HTML
  end
end
