# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Hulas helpdesk: ticket form, lists and replies for SAP B1 support. Safe to run again.

UserInfo.current_user_id = 1

agent    = Role.find_by!(name: 'Agent')
customer = Role.find_by!(name: 'Customer')

group = Group.find_by!(name: 'IT Support')
agent.update!(note: 'IT staff: work on all tickets of IT Support.')
customer.update!(note: 'Hulas staff: ask for help and see only their own tickets.')
# Access comes from the role, so a new IT person only needs the role Agent.
agent.group_names_access_map = agent.group_names_access_map.merge(group.name => 'full')

domain  = 'hulasgroup.com'
# Staff must not see each other's tickets. Newer Zammad versions renamed this setting.
private_tickets = Organization.column_names.include?('shared') ? { shared: false } : { sharing_mode: 'none' }
company = Organization.find_or_initialize_by(name: 'Hulas Group')
company.update!(domain: domain, domain_assignment: true, active: true, **private_tickets,
                note: 'Everyone with a Hulas email address.', created_by_id: 1, updated_by_id: 1)
User.where(organization_id: nil).where('LOWER(email) LIKE ?', "%@#{domain}").find_each { |user| user.update!(organization: company) }

it_staff = %w[krishna utshav].index_with { |name| User.where(active: true).order(:id).find_by('LOWER(login) LIKE ?', "#{name}.%@#{domain}") }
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
ObjectManager::Attribute.migration_execute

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

reply = Trigger.find_by(name: 'auto reply (on new tickets)')
reply&.update!(perform: { 'notification.email' => {
                 'recipient' => 'article_last_sender',
                 'subject'   => 'We got your request',
                 'body'      => <<~'HTML',
                   <div>Hello,</div><br/>
                   <div>We have received your request. Your ticket number is <b>#{ticket.number}</b>.</div><br/>
                   <div>To help us fix it faster, please reply to this email with:</div>
                   <ul>
                   <li>a screenshot of the whole window, including any message at the bottom</li>
                   <li>what you were trying to do, for example "add a sales order"</li>
                   <li>the document number, if there is one</li>
                   </ul>
                   <div>Already sent these? Then you do not need to do anything.</div><br/>
                   <div>#{config.product_name}</div>
                 HTML
               } })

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
