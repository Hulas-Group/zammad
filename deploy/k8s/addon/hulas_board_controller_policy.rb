# Copyright (C) 2012-2027 Zammad Foundation, https://zammad-foundation.org/

class Controllers::HulasBoardControllerPolicy < Controllers::ApplicationControllerPolicy
  default_permit!('ticket.agent')
  permit! :limits, to: HulasBoard::PERMISSION
end
