# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

if Setting.get('system_init_done')
  puts 'Already set up, nothing to do.'
  exit
end

UserInfo.current_user_id = 1

email    = ENV.fetch('ADMIN_EMAIL').downcase
password = "Hd1-#{SecureRandom.hex(10)}"

ActiveRecord::Base.transaction do
  group = Group.find(1)
  group.update!(name: 'IT Support')

  admin = User.create!(
    login:     email,
    email:     email,
    password:  password,
    firstname: 'Helpdesk',
    lastname:  'Admin',
    active:    true,
    roles:     Role.where(name: %w[Admin Agent]),
  )
  admin.group_names_access_map = { group.name => 'full' }
  admin.save!

  Setting.set('product_name', 'Hulas IT Support')
  Setting.set('organization', 'Hulas Group')
  Setting.set('timezone_default', ENV['TZ']) if ENV['TZ'].present?
  Setting.set('user_create_account', false)
  Setting.set('system_init_done', true)
end

puts "Admin login:    #{email}"
puts "Admin password: #{password}"
