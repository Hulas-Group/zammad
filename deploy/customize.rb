# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Hulas helpdesk: the first ticket form, lists, emails and replies. Each thing is added once. After that it
# belongs to System settings: a changed or deleted one is never touched again.

UserInfo.current_user_id = 1

Setting.find_by(name: 'hulas_setup') || Setting.create!(
  title: 'Hulas setup', name: 'hulas_setup', area: 'Hulas', description: 'What the setup has already added.', options: {}, state: [], frontend: false
)
DONE     = Setting.get('hulas_setup')
EXISTING = Trigger.exists?(name: 'Hulas: high priority when stuck')

def once(key)
  return if DONE.include?(key)

  yield
  DONE << key
end

# Zammad's own things are only changed on a new installation.
def at_first(key)
  once(key) { yield if !EXISTING }
end

def setting(name, value)
  once("Setting: #{name}") do
    current = Setting.find_by!(name: name)
    Setting.set(name, value) if current.state_current == current.state_initial
  end
end

agent    = Role.find_by!(name: 'Agent')
customer = Role.find_by!(name: 'Customer')
group    = Group.where(active: true).reorder(:id).first

at_first('Roles') do
  agent.update!(note: 'IT staff: work on all tickets.')
  customer.update!(note: 'Staff: ask for help and see only their own tickets.')
  # Access comes from the role, so a new IT person only needs the role Agent.
  agent.group_names_access_map = agent.group_names_access_map.merge(group.name => 'full')
end
once('Role: help pages') { agent.permission_grant('knowledge_base.editor') if !agent.with_permission?('knowledge_base.editor') }

once('Organization') do
  domain = Setting.get('fqdn').split('.', 2).last
  next if Organization.exists?(domain_assignment: true)

  # Staff must not see each other's tickets. Newer Zammad versions renamed this setting.
  private_tickets = Organization.column_names.include?('shared') ? { shared: false } : { sharing_mode: 'none' }
  company = Organization.find_or_initialize_by(name: Setting.get('organization'))
  company.update!(domain: domain, domain_assignment: true, active: true, **private_tickets, created_by_id: 1, updated_by_id: 1)
  User.where(organization_id: nil).where('LOWER(email) LIKE ?', "%@#{domain}").find_each { |user| user.update!(organization: company) }
end

def field(name, display, position, options, screens)
  return if ObjectManager::Attribute.get(object: 'Ticket', name: name)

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
field('vendor_step', 'Outside vendor', 34, { 'sent' => 'With vendor', 'fixed' => 'Check the fix', 'done' => 'Done' }, screens.call(hidden, hidden))
if !ObjectManager::Attribute.get(object: 'Ticket', name: 'vendor_org')
  ObjectManager::Attribute.add(
    force: true, object: 'Ticket', name: 'vendor_org', display: 'Vendor number', data_type: 'integer',
    data_option: { default: nil, null: true, min: 0, max: 2_147_483_647 },
    active: true, screens: {}, position: 35, created_by_id: 1, updated_by_id: 1, to_create: true, to_migrate: false, to_delete: false
  )
end
field('work_size', 'Size', 36, { 's' => 'Small', 'm' => 'Medium', 'l' => 'Large' }, screens.call(hidden, hidden))
{
  'sprint_number'  => ['Sprint number', 'integer', { default: nil, null: true, min: 0, max: 2_147_483_647 }, 37],
  'blocked_reason' => ['Blocked because', 'input', { type: 'text', default: '', null: true, maxlength: 200 }, 38],
}.each do |name, (display, type, option, position)|
  next if ObjectManager::Attribute.get(object: 'Ticket', name: name)

  ObjectManager::Attribute.add(
    force: true, object: 'Ticket', name: name, display: display, data_type: type, data_option: option,
    active: true, screens: {}, position: position, created_by_id: 1, updated_by_id: 1, to_create: Ticket.column_names.exclude?(name), to_migrate: false, to_delete: false
  )
end
if !ObjectManager::Attribute.get(object: 'User', name: 'anydesk_id')
  ObjectManager::Attribute.add(
    force: true, object: 'User', name: 'anydesk_id', display: 'AnyDesk ID', data_type: 'input',
    data_option: { type: 'text', default: '', null: true, maxlength: 121, item_class: 'formGroup--halfSize', permission: ['ticket.agent', 'admin.user'] },
    active: true, screens: { 'edit' => { '-all-' => { 'null' => true } }, 'create' => { '-all-' => { 'null' => true } }, 'view' => { 'ticket.agent' => { 'shown' => true } } },
    position: 650, created_by_id: 1, updated_by_id: 1, to_create: User.column_names.exclude?('anydesk_id'), to_migrate: false, to_delete: false
  )
end
# Staff must not get these fields at all, not even hidden ones.
once('Fields for IT only') do
  %w[vendor_step vendor_org work_size sprint_number blocked_reason].each do |name|
    attribute = ObjectManager::Attribute.get(object: 'Ticket', name: name)
    attribute.update_columns(data_option: attribute.data_option.merge('permission' => ['ticket.agent'])) # rubocop:disable Rails/SkipsModelValidations
  end
end
# Without a message, because that makes all Zammad processes stop at once. deploy.sh restarts them instead.
ObjectManager::Attribute.migration_execute(false)

once('Vendors') do
  # Vendors have no ticket permission at all. They only reach their own screen.
  Permission.create_if_not_exists(name: 'hulas_vendor', label: 'Vendor', description: 'Work on tickets that IT sent to their company.', preferences: { prio: 1900 })
  vendor = Role.find_by(name: 'Vendor') || Role.create!(name: 'Vendor', note: 'Outside companies. They see only what IT sent them.', default_at_signup: false, active: true, created_by_id: 1, updated_by_id: 1)
  %w[hulas_vendor user_preferences].each { |permission| vendor.permission_grant(permission) }
  Setting.find_by(name: 'hulas_vendor_remind_days') || Setting.create!(
    title: 'Vendor reminder', name: 'hulas_vendor_remind_days', area: 'Hulas', description: 'Days without an answer before a vendor gets a reminder.', options: {}, state: 2, frontend: false
  )
end

once('Board') do
  Permission.create_if_not_exists(name: 'hulas_scrum', label: 'Scrum master', description: 'Plan, start and complete sprints, and set the limits of the board.', preferences: { prio: 1910 })
  master = Role.find_by(name: 'Scrum master') || Role.create!(name: 'Scrum master', note: 'Runs the sprints and the board. Tick Agent too.', default_at_signup: false, active: true, created_by_id: 1, updated_by_id: 1)
  master.permission_grant('hulas_scrum')
  { 'hulas_board_limits' => ['Limits of the board', {}], 'hulas_sprints' => ['Sprints', []] }.each do |name, (title, state)|
    Setting.find_by(name: name) || Setting.create!(title: title, name: name, area: 'Hulas', description: 'Changed on the board.', options: {}, state: state, frontend: false)
  end
end

def save(model, name, attributes)
  once("#{model}: #{name}") do
    model.exists?(name: name) || model.create!(name: name, created_by_id: 1, updated_by_id: 1, active: true, **attributes)
  end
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

# These rows replace the triggers that did this before. The person for SAP is taken over from them.
once('Ticket rules') do
  before = Trigger.where('name LIKE ?', 'Hulas: SAP tickets to %').reorder(:id).first
  person = before&.perform&.dig('ticket.owner_id', 'value').presence&.to_i
  row    = ->(topic, words, owner_id: nil, subject_only: false) { { 'topic' => topic, 'words' => words, 'subject_only' => subject_only, 'owner_id' => owner_id } }
  Setting.find_by(name: 'hulas_ticket_rules') || Setting.create!(
    title: 'Ticket rules', name: 'hulas_ticket_rules', area: 'Hulas', description: 'Finds the topic and the IT person of a new ticket.', options: {}, frontend: false,
    state: [
      row.call('sap', ['sap'], owner_id: person),
      row.call('printer', %w[printer printers printing scanner scanners toner cartridge]),
      row.call('network', %w[wifi wi-fi internet network vpn]),
      row.call('computer', %w[laptop computer desktop keyboard mouse monitor]),
      # People write "I sent an email" about anything, so only the subject counts here.
      row.call('email', %w[outlook teams mailbox email emails e-mail], subject_only: true),
    ]
  )
  Trigger.where(name: ['Hulas: SAP emails get the SAP topic', 'Hulas: SAP emails with SAP in text', 'Hulas: find topic 1 printer',
                       'Hulas: find topic 2 internet', 'Hulas: find topic 3 computer', 'Hulas: find topic 4 email'])
    .or(Trigger.where('name LIKE ?', 'Hulas: SAP tickets to %')).destroy_all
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
if !Trigger.exists?(name: 'Hulas: tell staff 1 we got it')
  once('Trigger: auto reply') { Trigger.find_by(name: 'auto reply (on new tickets)')&.update!(active: false) }
end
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
setting('ticket_hook_position', 'none')
setting('postmaster_follow_up_search_in', %w[references body])
setting('ticket_subject_size', '250')

once('Signature') do
  next if Signature.exists?(name: 'Hulas IT Support')

  signature = Signature.create!(name: 'Hulas IT Support', active: true, created_by_id: 1, updated_by_id: 1,
                                body: %(<div>\#{user.firstname} \#{user.lastname}<br>\#{config.product_name}<br><a href="#{ticket_link}">Open your ticket</a></div>))
  group.update!(signature: signature) if group.signature.nil? || group.signature.name == 'default'
end

once('Working hours and limits') do
  next if Sla.exists?

  calendar = Calendar.find_by(name: 'Hulas working hours') || Calendar.create!(
    name: 'Hulas working hours', timezone: Setting.get('timezone_default').presence || 'Asia/Kathmandu', default: true, created_by_id: 1, updated_by_id: 1,
    business_hours: %w[mon tue wed thu fri sat sun].index_with { |day| { 'active' => day != 'sat', 'timeframes' => [['10:00', '18:00']] } }
  )
  working_day = 8 * 60
  {
    "Hulas 1: can't work"      => [{ 'ticket.can_work' => { 'operator' => 'is', 'value' => ['no'] } }, 60, working_day],
    'Hulas 2: everything else' => [{}, 4 * 60, 3 * working_day],
  }.each do |name, (condition, first_answer, solution)|
    Sla.create!(name: name, calendar: calendar, condition: condition, first_response_time: first_answer, solution_time: solution, created_by_id: 1, updated_by_id: 1)
  end
end

# The address of the Teams channel is a secret, so it is entered in Zammad and not here.
once('Teams') do
  teams = Webhook.find_by(name: 'Hulas: Microsoft Teams') || Webhook.create!(
    name: 'Hulas: Microsoft Teams', endpoint: 'https://example.com/paste-the-teams-address-here', active: false, ssl_verify: true,
    pre_defined_webhook_type: 'MicrosoftTeams', customized_payload: false, created_by_id: 1, updated_by_id: 1
  )
  save(Trigger, 'Hulas: tell Teams about new tickets', {
         **rule, condition: created, perform: { 'notification.webhook' => { 'webhook_id' => [teams.id] } }
       })
end

days = ->(names) { %w[Mon Tue Wed Thu Fri Sat Sun].index_with { |day| names.include?(day) } }
{
  'Hulas: morning list for IT staff' => ['HulasReports.daily', %w[Mon Tue Wed Thu Fri Sat Sun]],
  'Hulas: remind vendors'            => ['HulasVendorMail.remind', %w[Mon Tue Wed Thu Fri Sat Sun]],
  'Hulas: weekly numbers'            => ['HulasReports.weekly', %w[Sun]],
}.each do |name, (method, on)|
  save(Scheduler, name, { method: method, period: 1.hour, prio: 2, timeplan: { 'days' => days.call(on), 'hours' => { '10' => true }, 'minutes' => { '0' => true } } })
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
  once("Overview: #{link}") do
    overview = Overview.find_or_initialize_by(link: link)
    next if EXISTING && overview.persisted?

    overview.update!(
      name: name, prio: prio, role_ids: [agent.id], condition: condition, active: true, created_by_id: 1, updated_by_id: 1,
      order: { 'by' => 'created_at', 'direction' => 'DESC' },
      view: { 's' => columns, 'view_mode_default' => 's' }
    )
  end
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
list.call('With vendor', 'with_vendor', 42, { 'ticket.vendor_step' => { 'operator' => 'is', 'value' => ['sent'] } })
list.call('Check the fix', 'check_fix', 43, { 'ticket.vendor_step' => { 'operator' => 'is', 'value' => ['fixed'] } })
list.call('Waiting', 'waiting', 40, { 'ticket.state_id' => waiting })
list.call('All open', 'all_open', 50, { 'ticket.state_id' => open_states })
at_first('Zammad lists') do
  Overview.where(link: %w[my_pending_reached my_subscribed_tickets all_pending_reached all_escalated my_replacement_tickets my_organization_tickets])
    .find_each { |overview| overview.update!(active: false) }
end

setting('ui_ticket_create_available_types', %w[phone-in email-out])
at_first('Sample user') { User.find_by(login: 'nicole.braun@zammad.org')&.update!(active: false) }

twelve_hours = 12.hours.to_i.to_s
setting('session_timeout', %w[default admin ticket.agent ticket.customer].index_with(twelve_hours))
setting('user_create_account', false)
setting('api_password_access', false)
setting('two_factor_authentication_method_authenticator_app', true)

once('Sign-in: client secret') do
  openid = Setting.find_by!(name: 'auth_openid_connect_credentials')
  fields = openid.options['form']
  if fields.none? { |field| field['name'] == 'client_secret' }
    secret = { 'display' => 'Client secret', 'null' => true, 'name' => 'client_secret', 'tag' => 'input', 'input_type' => 'password' }
    openid.options['form'] = fields.flat_map { |field| field['name'] == 'identifier' ? [field, secret] : [field] }
    openid.save!
  end
end

Setting.set('hulas_setup', DONE)

puts 'Done. Restart Zammad to load the new form fields.'
