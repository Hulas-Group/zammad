# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

# The AnyDesk ID of each person, so IT does not have to ask for it again. IT opens it with a link on the ticket.
module HulasAnydesk
  FIELD  = 'anydesk_id'.freeze
  FORMAT = %r{\A(\d{9,10}|[\w.-]{1,60}@[\w.-]{1,60})\z}

  module_function

  def ready?
    User.column_names.include?(FIELD)
  end

  # People copy the number with spaces.
  def clean(value)
    value.to_s.gsub(%r{[[:space:]]}, '')
  end

  module Check
    extend ActiveSupport::Concern

    included do
      before_save :check_anydesk_id, if: -> { HulasAnydesk.ready? && anydesk_id_changed? }
    end

    private

    def check_anydesk_id
      self.anydesk_id = HulasAnydesk.clean(anydesk_id)
      return if anydesk_id.empty? || anydesk_id.match?(FORMAT)

      raise Exceptions::UnprocessableContent, __('An AnyDesk ID has 9 or 10 digits. Please check it.')
    end
  end
end

Rails.application.config.to_prepare do
  User.include(HulasAnydesk::Check)
end
