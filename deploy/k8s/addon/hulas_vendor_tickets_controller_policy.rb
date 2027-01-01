# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class Controllers::HulasVendorTicketsControllerPolicy < Controllers::ApplicationControllerPolicy
  default_permit!('hulas_vendor')
end
