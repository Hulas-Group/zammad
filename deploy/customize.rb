# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Hulas helpdesk: ticket form, lists and replies for SAP B1 support. Safe to run again.

UserInfo.current_user_id = 1

agent    = Role.find_by!(name: 'Agent')
customer = Role.find_by!(name: 'Customer')

group = Group.find_by!(name: 'IT Support')
agent.update!(note: 'IT staff: work on all tickets of IT Support.')
customer.update!(note: 'Hulas staff: ask for help and see only their own tickets.')
# Access comes from the role, so a new IT person only needs the role Agent.
agent.permission_grant('knowledge_base.editor') if !agent.with_permission?('knowledge_base.editor')
agent.group_names_access_map = agent.group_names_access_map.merge(group.name => 'full')

domain = 'hulasgroup.com'
# Staff must not see each other's tickets. Newer Zammad versions renamed this setting.
private_tickets = Organization.column_names.include?('shared') ? { shared: false } : { sharing_mode: 'none' }
company = Organization.find_or_initialize_by(name: 'Hulas Group')
company.update!(domain: domain, domain_assignment: true, active: true, **private_tickets,
                note: 'Everyone with a Hulas email address.', created_by_id: 1, updated_by_id: 1)
User.where(organization_id: nil).where('LOWER(email) LIKE ?', "%@#{domain}").find_each { |user| user.update!(organization: company) }

it_staff = %w[krishna utshav].index_with { |name| User.where(active: true).reorder(:id).find_by('LOWER(login) LIKE ?', "#{name}.%@#{domain}") }
it_staff.each do |name, user|
  if user
    user.update!(roles: (user.roles.to_a - [customer]) | [agent])
  else
    puts "No active account for #{name}. Add it under Users, then run this again."
  end
end

def field(name, display, position, options, screens)
  ObjectManager::Attribute.add(
    force: true, object: 'Ticket', name: name, display: display, data_type: 'select',
    data_option: { options: options, default: '', nulloption: true, null: true, multiple: false, translate: false, maxlength: 255 },
    active: true, screens: screens, position: position, created_by_id: 1, updated_by_id: 1,
    to_create: Ticket.column_names.exclude?(name), to_migrate: false, to_delete: false
  )
end

ask     = { 'shown' => true, 'required' => true, 'item_class' => 'column' }
offer   = { 'shown' => true, 'required' => false, 'item_class' => 'column' }
hidden  = { 'shown' => false, 'required' => false, 'item_class' => 'column' }
screens = lambda do |on_create_customer, other|
  { 'create_middle' => { 'ticket.customer' => on_create_customer, 'ticket.agent' => other }, 'edit' => { 'ticket.agent' => other } }
end

field('help_topic', 'What do you need help with?', 30, {
        'sap' => 'SAP B1', 'computer' => 'Computer or laptop', 'email' => 'Email or Teams',
        'network' => 'Internet or Wi-Fi', 'printer' => 'Printer', 'other' => 'Something else'
      }, screens.call(ask, offer))
field('sap_area', 'Which part of SAP?', 31, {
        'sales' => 'Sales', 'purchasing' => 'Purchasing', 'stock' => 'Stock', 'accounts' => 'Accounts',
        'production' => 'Production', 'login' => 'Cannot log in', 'slow' => 'Slow or frozen', 'unsure' => 'Not sure'
      }, screens.call(hidden, hidden))
field('can_work', 'Can you still work?', 32, {
        'yes' => 'Yes', 'partly' => 'Partly', 'no' => "No, I'm stuck"
      }, screens.call(ask, offer))
field('staff_answer', 'Was this solved?', 33, { 'yes' => 'Yes', 'no' => 'No' }, screens.call(hidden, hidden))
# Without a message, because that makes all Zammad processes stop at once. deploy.sh restarts them instead.
ObjectManager::Attribute.migration_execute(false)

def save(model, name, attributes)
  model.find_or_initialize_by(name: name).update!(created_by_id: 1, updated_by_id: 1, active: true, **attributes)
end

save(CoreWorkflow, 'Hulas: ask for the SAP area', {
       object:             'Ticket',
       condition_selected: { 'ticket.help_topic' => { 'operator' => 'is', 'value' => ['sap'] } },
       perform:            { 'ticket.sap_area' => { 'operator' => 'show', 'show' => 'true' } },
     })
save(CoreWorkflow, 'Hulas: hide the state from staff', {
       object:             'Ticket',
       condition_selected: { 'session.role_ids' => { 'operator' => 'is', 'value' => [customer.id.to_s] } },
       perform:            { 'ticket.state_id' => { 'operator' => 'hide', 'hide' => 'true' } },
     })

created = { 'ticket.action' => { 'operator' => 'is', 'value' => 'create' } }
rule    = { activator: 'action', execution_condition_mode: 'selective' }
save(Trigger, 'Hulas: high priority when stuck', {
       **rule,
       condition: { **created, 'ticket.can_work' => { 'operator' => 'is', 'value' => ['no'] } },
       perform:   { 'ticket.priority_id' => { 'value' => Ticket::Priority.find_by!(name: '3 high').id.to_s } },
     })
# Triggers run in name order: the topic must be set before the ticket is assigned.
{ 'Hulas: SAP emails get the SAP topic' => 'ticket.title', 'Hulas: SAP emails with SAP in text' => 'article.body' }.each do |name, text|
  save(Trigger, name, {
         **rule,
         condition: { **created, text => { 'operator' => 'matches regex', 'value' => '(^|[^a-zA-Z])[Ss][Aa][Pp]([^a-zA-Z]|$)' } },
         perform:   { 'ticket.help_topic' => { 'value' => 'sap' } },
       })
end

if it_staff['utshav']
  save(Trigger, 'Hulas: SAP tickets to Utshav', {
         **rule,
         condition: { **created, 'ticket.help_topic' => { 'operator' => 'is', 'value' => ['sap'] } },
         perform:   { 'ticket.owner_id' => { 'pre_condition' => 'specific', 'value' => it_staff['utshav'].id.to_s } },
       })
end

# A rule per topic for tickets that have none yet. SAP has its own rules, which run after these and win.
word = ->(words) { "(^|[^a-zA-Z])(#{words})([^a-zA-Z]|$)" }
{
  '1 printer'  => ['printer', 'printers?|printing|scanners?|toner|cartridge', true],
  '2 internet' => ['network', 'wi-?fi|internet|network|vpn', true],
  '3 computer' => ['computer', 'laptop|computer|desktop|keyboard|mouse|monitor', true],
  # People write "I sent an email" about anything, so only the subject counts here.
  '4 email'    => ['email', 'outlook|teams|mailbox|e-?mails?', false],
}.each do |name, (topic, words, text_too)|
  places = ['ticket.title', *('article.body' if text_too)]
  save(Trigger, "Hulas: find topic #{name}", {
         **rule,
         condition: { operator: 'AND', conditions: [
           { name: 'ticket.action', operator: 'is', value: 'create' },
           { name: 'ticket.help_topic', operator: 'is', value: [''] },
           { operator: 'OR', conditions: places.map { |place| { name: place, operator: 'matches regex', value: word.call(words) } } },
         ] },
         perform:   { 'ticket.help_topic' => { 'value' => topic } },
       })
end

# Emails to staff. The add-on sends them as replies in the conversation the person started.
# Zammad fills in these placeholders when it sends the email.
# rubocop:disable Lint/InterpolationCheck
ticket_link = '#{config.http_type}://#{config.fqdn}/#ticket/zoom/#{ticket.id}'
email = lambda do |status, text, to: 'ticket_customer'|
  { 'notification.email' => {
    'recipient' => to,
    'subject'   => '#{ticket.title}',
    'body'      => <<~HTML,
      <div>Hello,</div><br>
      <div>#{text}</div><br>
      <div>Ticket: <b>\#{config.ticket_hook}\#{ticket.number}</b><br>Status: <b>#{status}</b><br>Handled by: <b>\#{ticket.owner.fullname}</b></div><br>
      <div><a href="#{ticket_link}">Open your ticket</a></div><br>
      <div>To add something, reply to this email. To open the ticket for the first time, choose "Forgot password?" on the sign-in page.</div><br>
      <div>\#{config.product_name}</div>
    HTML
  } }
end
Trigger.find_by(name: 'auto reply (on new tickets)')&.update!(active: false)
sender = ->(name) { [Ticket::Article::Sender.find_by!(name: name).id.to_s] }
save(Trigger, 'Hulas: tell staff 1 we got it', {
       **rule,
       condition: { **created, 'article.sender_id' => { 'operator' => 'is', 'value' => sender.call('Customer') } },
       perform:   email.call('New', 'We have your request. If you have not sent one yet, a screenshot of the whole window helps us most.'),
     })

# An answer by IT staff already is an email, so these two only follow a change without one.
quiet = [{ name: 'article.action', operator: 'is not', value: 'create' }]
{
  'Hulas: tell staff 2 work started' => ['open', quiet, 'We are working on your request.', 'In progress'],
  'Hulas: tell staff 3 waiting'      => ['pending reminder', quiet, 'We need something from you before we can go on. Please check our last message and reply to this email.', 'Waiting for you'],
  'Hulas: tell staff 4 solved'       => ['closed', [], 'We think your request is solved.<br><br><b>Was this solved?</b> <a href="#{ticket.solved_link}">Answer yes or no</a>', 'Solved'],
}.each do |name, (state_name, extra, text, status)|
  save(Trigger, name, {
         **rule,
         condition: { operator: 'AND', conditions: [
           { name: 'ticket.action', operator: 'is', value: 'update' },
           { name: 'ticket.state_id', operator: 'has changed', value: [] },
           { name: 'ticket.state_id', operator: 'is', value: [Ticket::State.find_by!(name: state_name).id.to_s] },
           *extra,
         ] },
         perform:   email.call(status, text),
       })
end
# rubocop:enable Lint/InterpolationCheck

# Every 3 days while we wait, until the person has been silent for 2 weeks.
save(Trigger, 'Hulas: remind staff who did not answer', {
       activator: 'time', execution_condition_mode: 'selective',
       condition: {
         'ticket.pending_time'             => { 'operator' => 'has reached' },
         'ticket.last_contact_customer_at' => { 'operator' => 'within last (relative)', 'value' => '14', 'range' => 'day' },
       },
       perform:   {
         **email.call('Waiting for you', 'We are still waiting for your answer. Please check our last message and reply to this email.'),
         'ticket.pending_time' => { 'operator' => 'relative', 'value' => '3', 'range' => 'day' },
       },
     })

# Replies are matched by the conversation, or by the number in the text below it. A number in the
# subject would start a new conversation in Outlook and Gmail.
Setting.set('ticket_hook_position', 'none')
Setting.set('postmaster_follow_up_search_in', %w[references body])
Setting.set('ticket_subject_size', '250')

signature = Signature.find_or_initialize_by(name: 'Hulas IT Support')
if signature.new_record?
  signature.update!(active: true, created_by_id: 1, updated_by_id: 1,
                    body: %(<div>\#{user.firstname} \#{user.lastname}<br>\#{config.product_name}<br><a href="#{ticket_link}">Open your ticket</a></div>))
  group.update!(signature: signature) if group.signature.nil? || group.signature.name == 'default'
end

# Working hours and time limits are only added once, so changes made in Zammad stay.
calendar = Calendar.find_by(name: 'Hulas working hours') || Calendar.create!(
  name: 'Hulas working hours', timezone: Setting.get('timezone_default').presence || 'Asia/Kathmandu', default: true, created_by_id: 1, updated_by_id: 1,
  business_hours: %w[mon tue wed thu fri sat sun].index_with { |day| { 'active' => day != 'sat', 'timeframes' => [['10:00', '18:00']] } }
)
working_day = 8 * 60
{
  "Hulas 1: can't work"      => [{ 'ticket.can_work' => { 'operator' => 'is', 'value' => ['no'] } }, 60, working_day],
  'Hulas 2: everything else' => [{}, 4 * 60, 3 * working_day],
}.each do |name, (condition, first_answer, solution)|
  next if Sla.exists?(name: name)

  Sla.create!(name: name, calendar: calendar, condition: condition, first_response_time: first_answer, solution_time: solution, created_by_id: 1, updated_by_id: 1)
end

# The address of the Teams channel is a secret, so it is entered in Zammad and not here.
teams = Webhook.find_by(name: 'Hulas: Microsoft Teams') || Webhook.create!(
  name: 'Hulas: Microsoft Teams', endpoint: 'https://example.com/paste-the-teams-address-here', active: false, ssl_verify: true,
  pre_defined_webhook_type: 'MicrosoftTeams', customized_payload: false, created_by_id: 1, updated_by_id: 1
)
save(Trigger, 'Hulas: tell Teams about new tickets', {
       **rule, condition: created, perform: { 'notification.webhook' => { 'webhook_id' => [teams.id] } }
     })

days = ->(names) { %w[Mon Tue Wed Thu Fri Sat Sun].index_with { |day| names.include?(day) } }
{
  'Hulas: morning list for IT staff' => ['HulasReports.daily', %w[Mon Tue Wed Thu Fri Sat Sun]],
  'Hulas: weekly numbers'            => ['HulasReports.weekly', %w[Sun]],
}.each do |name, (method, on)|
  save(Scheduler, name, { method: method, period: 1.hour, prio: 2, timeplan: { 'days' => days.call(on), 'hours' => { '10' => true }, 'minutes' => { '0' => true } } })
end

# Drafts of help pages for IT to check and publish. Existing help pages are never changed.
if KnowledgeBase.none?
  english = Locale.find_by!(locale: 'en-us')
  base    = KnowledgeBase.create!(
    iconset: 'FontAwesome', color_highlight: '#b53c12', color_header: '#ffffff', color_header_link: '#1f2328',
    homepage_layout: 'grid', category_layout: 'grid', active: true, kb_locales_attributes: [{ system_locale_id: english.id, primary: true }]
  )
  language = base.kb_locales.first
  {
    'SAP B1: sign in'              => {
      'I cannot sign in to SAP'           => ['Check that the right company is selected.', 'Check that Caps Lock is off, then type your user name and password again.', 'After several wrong passwords SAP locks the user. Only IT can unlock it, so send us a ticket with your SAP user name.'],
      'SAP says there is no free licence' => ['Close SAP on every other computer where you are signed in.', 'Wait two minutes and sign in again.', 'If the message stays, send us a ticket with a screenshot of it.'],
    },
    'SAP B1: documents'            => {
      'I cannot add a document'                        => ['Read the message in the bar at the very bottom of the SAP window. It says what is missing.', 'Correct that field and choose Add again.', 'If the message is not clear, send us a screenshot of the whole window with the message visible.'],
      'Date deviates from permissible range'           => ['Check the posting date of the document. It is often a wrong month or year.', 'If the date is right, the period is closed. Ask the accounts department to open it.'],
      'Quantity falls into negative inventory'         => ['Check the warehouse in the document row.', 'Check how many are in stock in that warehouse.', 'If goods have arrived but are not in SAP yet, the goods receipt must be added first.'],
      'Another user changed the document (ODBC -2039)' => ['Copy what you typed, then close the document without saving.', 'Open it again and enter your change once more.', 'If it happens every time, send us the document type and number.'],
    },
    'SAP B1: slow or not printing' => {
      'SAP is slow or frozen' => ['Wait two minutes. Large reports can take that long.', 'Ask a colleague whether SAP is slow for them too, and tell us in the ticket.', 'If only yours is slow, close SAP, restart the computer and try again.'],
      'SAP does not print'    => ['Print a page from another program, for example Word. If that fails too, the printer is the problem and not SAP.', 'In SAP, open the print preview. If it looks right, check which printer is chosen.', 'Send us a ticket with the name of the printer and the document number.'],
    },
    'Ask IT for help'              => {
      'What to write in a ticket' => ['Say what you were doing, for example "adding a sales order".', 'Add a screenshot of the whole window. On Windows press Windows + Shift + S, then paste it into the email with Ctrl + V.', 'Add the document number and the company.', 'Say whether you can still work.'],
    },
  }.each do |category_title, pages|
    category = KnowledgeBase::Category.create!(
      knowledge_base: base, category_icon: 'f115', translations_attributes: [{ title: category_title, kb_locale_id: language.id }]
    )
    pages.each do |title, steps|
      KnowledgeBase::Answer.create!(
        category: category, translations_attributes: [{
          title: title, kb_locale_id: language.id, content_attributes: { body: "<ol>#{steps.map { |step| "<li>#{ERB::Util.html_escape(step)}</li>" }.join}</ol>" }
        }]
      )
    end
  end
end

{
  'Ask for a screenshot' => ['screenshot', 'Could you please send us a screenshot of the whole SAP window? The message in the bar at the very bottom helps us most.<br><br>On Windows, press <b>Windows + Shift + S</b>, mark the window, then press <b>Ctrl + V</b> in your reply.'],
  'Ask for the document' => ['document', 'Which document is this about? Please send us its type and number, for example "Sales Order 1234", and the company you are logged in to.'],
  'Ask to log in again'  => ['relogin', 'Please close SAP B1 completely, open it again and try once more. Does the same message appear?'],
  'Solved'               => ['solved', 'This should be working now. Please try again. If it still does not work, just reply to this message.'],
}.each do |name, (keyword, text)|
  save(TextModule, name, { keywords: keyword, content: "Hello,<br><br>#{text}<br><br>" })
end

# The dashboard add-on shows these three as buttons inside a ticket.
me = { 'pre_condition' => 'current_user.id', 'value' => '' }
state = ->(name) { { 'value' => Ticket::State.find_by!(name: name).id.to_s } }
{
  'Take it'          => { 'ticket.owner_id' => me, 'ticket.state_id' => state.call('open') },
  'Waiting for user' => {
    'ticket.owner_id'     => me,
    'ticket.state_id'     => state.call('pending reminder'),
    'ticket.pending_time' => { 'operator' => 'relative', 'value' => '2', 'range' => 'day' },
  },
  'Solved'           => { 'ticket.owner_id' => me, 'ticket.state_id' => state.call('closed') },
}.each do |name, perform|
  save(Macro, name, { perform: perform, ux_flow_next_up: 'none' })
end

list = lambda do |name, link, prio, condition, columns = %w[title customer help_topic priority owner created_at]|
  overview = Overview.find_by(link: link) || Overview.new(link: link)
  overview.update!(
    name: name, prio: prio, role_ids: [agent.id], condition: condition, active: true, created_by_id: 1, updated_by_id: 1,
    order: { 'by' => 'created_at', 'direction' => 'DESC' },
    view: { 's' => columns, 'view_mode_default' => 's' }
  )
end

open_states = { 'operator' => 'is', 'value' => Ticket::State.by_category_ids(:open).map(&:to_s) }
waiting     = { 'operator' => 'is', 'value' => [Ticket::State.find_by!(name: 'pending reminder').id.to_s] }
list.call('New, nobody assigned', 'all_unassigned', 10, {
            'ticket.state_id' => open_states, 'ticket.owner_id' => { 'operator' => 'is', 'pre_condition' => 'not_set' }
          })
list.call('My tickets', 'my_assigned', 20, {
            'ticket.state_id' => open_states, 'ticket.owner_id' => { 'operator' => 'is', 'pre_condition' => 'current_user.id' }
          })
list.call('SAP B1', 'sap_b1', 30, {
            'ticket.state_id' => open_states, 'ticket.help_topic' => { 'operator' => 'is', 'value' => ['sap'] }
          }, %w[title customer sap_area priority owner created_at])
list.call('Waiting', 'waiting', 40, { 'ticket.state_id' => waiting })
list.call('All open', 'all_open', 50, { 'ticket.state_id' => open_states })
Overview.where(link: %w[my_pending_reached my_subscribed_tickets all_pending_reached all_escalated my_replacement_tickets my_organization_tickets])
  .find_each { |overview| overview.update!(active: false) }

Setting.set('ui_ticket_create_available_types', %w[phone-in email-out])
User.find_by(login: 'nicole.braun@zammad.org')&.update!(active: false)

twelve_hours = 12.hours.to_i.to_s
Setting.set('session_timeout', %w[default admin ticket.agent ticket.customer].index_with(twelve_hours))
Setting.set('user_create_account', false)
Setting.set('api_password_access', false)
Setting.set('two_factor_authentication_method_authenticator_app', true)

puts 'Done. Restart Zammad to load the new form fields.'
