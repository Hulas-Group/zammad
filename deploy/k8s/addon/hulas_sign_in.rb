# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Roles given in the Hulas portal. They arrive with each sign-in through the portal as "company:module:role".
# Roles that somebody ticked in Zammad itself stay as they are.
module HulasSignIn
  PROVIDER = 'openid_connect'.freeze
  MODULE   = 'helpdesk'.freeze
  # The IT team works for the whole group, so an admin of another company cannot hand out its roles.
  IT_COMPANY = 'hulas-group'.freeze
  ROLES      = {
    'agent'        => %w[Agent],
    'scrum-master' => ['Agent', 'Scrum master'],
    'admin'        => %w[Agent Admin],
  }.freeze
  REMEMBER = 'hulas_portal_roles'.freeze

  module_function

  def given(entitlements)
    Array(entitlements).flat_map do |entitlement|
      company, mod, role = entitlement.to_s.split(':', 3)
      company == IT_COMPANY && mod == MODULE ? ROLES.fetch(role, []) : []
    end.uniq
  end

  # Takes away only what the portal gave before.
  def names(current, before, now)
    kept = (current - before) | now
    kept -= ['Customer'] if (now - current).include?('Agent')
    kept.empty? ? ['Customer'] : kept
  end

  def sync(user, entitlements)
    current = user.roles.pluck(:name)
    return if current.include?('Vendor')

    before = Array(user.preferences[REMEMBER])
    now    = given(entitlements)
    wanted = names(current, before, now)
    # A role that the person already had in Zammad was not given by the portal.
    from_portal = now - (current - before)
    return if wanted.sort == current.sort && from_portal.sort == before.sort

    save(user, wanted, from_portal)
  end

  def save(user, wanted, from_portal)
    UserInfo.with_user_id(1) do
      User.transaction do
        user.roles = Role.where(name: wanted, active: true)
        user.preferences[REMEMBER] = from_portal
        user.save!
      end
    end
  rescue Exceptions::UnprocessableContent => e
    # Zammad refuses to lose its last admin. That must not stop the sign-in.
    Rails.logger.error { "Hulas sign-in: roles of user #{user.id} not changed: #{e.message}" }
    user.reload
  else
    Rails.logger.info { "Hulas sign-in: user #{user.id} has the roles #{wanted.sort.join(', ')}" }
  end

  module Roles
    def find_from_hash(hash)
      with_portal_roles(super, hash)
    end

    def create_from_hash(hash, user = nil)
      with_portal_roles(super, hash)
    end

    private

    def with_portal_roles(authorization, hash)
      if authorization && hash['provider'] == PROVIDER
        HulasSignIn.sync(authorization.user.reload, hash.dig('extra', 'raw_info', 'entitlements'))
      end
      authorization
    end
  end
end

Rails.application.config.to_prepare do
  Authorization.singleton_class.prepend(HulasSignIn::Roles)
end
