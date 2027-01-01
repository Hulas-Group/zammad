# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class Controllers::HulasNoticesControllerPolicy < Controllers::ApplicationControllerPolicy
  default_permit!(['ticket.customer', HulasVendor::PERMISSION])
end
