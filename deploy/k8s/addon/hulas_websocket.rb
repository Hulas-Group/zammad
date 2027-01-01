# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

require 'em-websocket'

# Zammad names a live connection by its object_id, which is only unique inside one process.
# During a deploy two of these processes share the list of connections.
module HulasConnectionId
  def object_id
    @object_id ||= SecureRandom.random_number(1 << 62)
  end
end

EventMachine::WebSocket::Connection.prepend(HulasConnectionId)
