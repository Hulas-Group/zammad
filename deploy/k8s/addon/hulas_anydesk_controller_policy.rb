# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class Controllers::HulasAnydeskControllerPolicy < Controllers::ApplicationControllerPolicy
  default_permit!(['ticket.customer', 'ticket.agent'])
end
