# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# Roles given in the Hulas portal. The helpdesk tells the portal which kinds of access it has, the portal decides
# which roles have them, and the helpdesk asks at each sign-in what the person may do.
# Roles that somebody ticked in Zammad itself stay as they are.
module HulasSignIn
  PROVIDER = 'openid_connect'.freeze
  OPTIONS  = 'auth_openid_connect_credentials'.freeze
  # The IT team works for the whole group, so an admin of another company cannot hand out its roles.
  IT_COMPANY = 'hulas-group'.freeze
  LABELS     = {
    'tickets.ask'     => 'Ask IT for help and see their own tickets',
    'tickets.work'    => 'IT staff: work on the tickets of everybody',
    'sprints.plan'    => 'IT staff: plan sprints and set the limits of the board',
    'settings.manage' => 'IT staff: change the settings of the helpdesk',
  }.freeze
  SUGGESTED = {
    'User'         => %w[tickets.ask],
    'Agent'        => %w[tickets.ask tickets.work],
    'Scrum master' => %w[tickets.ask tickets.work sprints.plan],
    'Admin'        => %w[tickets.ask tickets.work settings.manage],
  }.freeze
  ACCESS = {
    'tickets.work'    => %w[Agent],
    'sprints.plan'    => ['Agent', 'Scrum master'],
    'settings.manage' => %w[Agent Admin],
  }.freeze
  # For a module with plain roles ("Role-based access" off in the portal).
  ROLES = {
    'agent'        => %w[Agent],
    'scrum-master' => ['Agent', 'Scrum master'],
    'admin'        => %w[Agent Admin],
  }.freeze
  REMEMBER   = 'hulas_portal_roles'.freeze
  TIMEOUTS   = { open_timeout: 3, read_timeout: 5, total_timeout: 8 }.freeze

  module_function

  def list(options = Setting.get(OPTIONS))
    {
      module:          options['identifier'].presence || 'helpdesk',
      title:           'IT Helpdesk',
      description:     'Ask IT for help and follow your requests.',
      access:          LABELS.map { |key, label| { key:, label: } },
      suggested_roles: SUGGESTED,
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
    access.present? ? access.flat_map { |key| ACCESS.fetch(key, []) }.uniq : names
  end

  def named(entitlements)
    mod = list[:module]
    Array(entitlements).flat_map do |entitlement|
      company, name, role = entitlement.to_s.split(':', 3)
      company == IT_COMPANY && name == mod ? ROLES.fetch(role, []) : []
    end.uniq
  end

  # Takes away only what the portal gave before.
  def names(current, before, now)
    kept = (current - before) | now
    kept -= ['Customer'] if (now - current).include?('Agent')
    kept.empty? ? ['Customer'] : kept
  end

  def sync(user, uid, entitlements)
    current = user.roles.pluck(:name)
    return if current.include?('Vendor')

    before = Array(user.preferences[REMEMBER])
    now    = given(uid, entitlements, before)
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
  OmniAuth::Strategies::OidcDatabase.singleton_class.prepend(HulasSignIn::Secret)
end
