# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Roles given in the Hulas portal. The helpdesk sends the portal its own roles, under the names they have here, and
# asks at each sign-in which of them the person has.
# Roles that somebody ticked in Zammad itself stay as they are.
module HulasSignIn
  PROVIDER = 'openid_connect'.freeze
  OPTIONS  = 'auth_openid_connect_credentials'.freeze
  # The IT team works for the whole group, so an admin of another company cannot hand out its roles.
  IT_COMPANY = 'hulas-group'.freeze
  PREFIX     = 'role.'.freeze
  # These two only add rights to those of an agent.
  WITH_AGENT = ['Admin', 'Scrum master'].freeze
  REMEMBER   = 'hulas_portal_roles'.freeze
  MAX_ROLES  = 12
  TIMEOUTS   = { open_timeout: 3, read_timeout: 5, total_timeout: 8 }.freeze

  module_function

  # "scrum-master" => the role "Scrum master"
  def roles
    Role.where(active: true).reorder(:name).index_by { |role| role.name.parameterize }.except('').first(MAX_ROLES).to_h
  end

  def list(options = Setting.get(OPTIONS))
    {
      module:          options['identifier'].presence || 'helpdesk',
      title:           'IT Helpdesk',
      description:     'Ask IT for help and follow your requests.',
      access:          roles.map { |key, role| { key: PREFIX + key, label: role.name, help: role.note.to_s.squish.truncate(200) } },
      suggested_roles: roles.to_h { |key, role| [role.name, [PREFIX + key]] },
    }
  end

  # The portal lives beside the sign-in server: auth.hulasgroup.com and app.hulasgroup.com.
  def portal(verb, path, params = {}, options = Setting.get(OPTIONS))
    issuer = URI.parse(options['issuer'].to_s)
    return if options['client_secret'].blank? || !issuer.host.to_s.start_with?('auth.')

    issuer.host = issuer.host.sub('auth.', 'app.')
    issuer.path = "/api/v1/#{path}"
    answer = UserAgent.public_send(verb, issuer.to_s, params,
                                   { json: true, user: options['identifier'], password: options['client_secret'].strip, **TIMEOUTS })
    return answer.data if answer.success?

    Rails.logger.error { "Hulas portal: #{path.split('/').first} failed: #{answer.code} #{answer.error}" }
    nil
  rescue => e
    Rails.logger.error { "Hulas portal: #{e.message}" }
    nil
  end

  def publish(options)
    portal(:put, 'access-list', list(options), options)
  end

  # Without an answer nobody gets anything new: only what they had and the token still names.
  def given(uid, entitlements, before)
    names  = named(entitlements)
    answer = portal(:get, "access/#{ERB::Util.url_encode(uid)}")
    return before & names if answer.nil?

    access = Array(answer['companies']).find { |company| company['id'] == IT_COMPANY }&.dig('access')
    access.present? ? zammad_names(access.map { |key| key.delete_prefix(PREFIX) }) : names
  end

  # For a module with plain roles ("Role-based access" off in the portal).
  def named(entitlements)
    start = "#{IT_COMPANY}:#{list[:module]}:"
    zammad_names(Array(entitlements).map(&:to_s).select { |name| name.start_with?(start) }.map { |name| name.delete_prefix(start) })
  end

  def zammad_names(keys)
    found = roles.values_at(*keys).compact.map(&:name)
    found.intersect?(WITH_AGENT) ? found | ['Agent'] : found
  end

  # Takes away only what the portal gave before. Somebody of IT is never a vendor, and a vendor is not staff.
  def names(current, before, now)
    kept = (current - before) | now
    kept -= ['Vendor'] if kept.include?('Agent')
    kept -= ['Customer'] if (now - current).intersect?(%w[Agent Vendor])
    kept.empty? ? ['Customer'] : kept
  end

  def sync(user, uid, entitlements)
    current = user.roles.pluck(:name)
    before  = Array(user.preferences[REMEMBER])
    return if current.include?('Vendor') && before.exclude?('Vendor')

    now    = given(uid, entitlements, before)
    wanted = names(current, before, now)
    # A role that the person already had in Zammad was not given by the portal.
    from_portal = (now & wanted) - (current - before)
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
        HulasSignIn.sync(authorization.user.reload, hash['uid'], hash.dig('extra', 'raw_info', 'entitlements'))
      end
      authorization
    end
  end

  # The portal gives each application a client secret. Zammad has no field for it and never sends one.
  module Secret
    def setup
      options = super
      secret  = options.delete('client_secret')
      return options if secret.blank?

      options.merge(client_auth_method: :basic, client_options: options[:client_options].merge(secret: secret.strip))
    end
  end
end

Rails.application.config.to_prepare do
  Authorization.singleton_class.prepend(HulasSignIn::Roles)
  Setting.after_commit(on: :update) { HulasSignIn.publish(state_current['value']) if name == HulasSignIn::OPTIONS }
  Role.after_commit { HulasSignIn.publish(Setting.get(HulasSignIn::OPTIONS)) if Setting.get('auth_openid_connect') }
  OmniAuth::Strategies::OidcDatabase.singleton_class.prepend(HulasSignIn::Secret)
end

# Each start of the website sends the list, so the portal knows the roles without anybody pressing a button.
Rails.application.config.after_initialize do
  Thread.new { Rails.application.executor.wrap { HulasSignIn.publish(Setting.get(HulasSignIn::OPTIONS)) if Setting.get('auth_openid_connect') } } if defined?(Puma::Launcher)
end
