# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class Controllers::HulasSprintsControllerPolicy < Controllers::ApplicationControllerPolicy
  default_permit!(HulasBoard::PERMISSION)
end
