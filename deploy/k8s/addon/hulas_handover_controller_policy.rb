# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class Controllers::HulasHandoverControllerPolicy < Controllers::ApplicationControllerPolicy
  default_permit!('ticket.agent')
end
