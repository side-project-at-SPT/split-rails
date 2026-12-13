class LobbyChannel < ApplicationCable::Channel
  def subscribed
    stream_from 'lobby_channel'

    LobbyPresence.add(current_user)
  end

  def receive(data)
    ActionCable.server.broadcast('lobby_channel', data)
  end

  def echo(data)
    message = {
      event: 'echo',
      user_id: current_user.id,
      message: data
    }
    ActionCable.server.broadcast 'lobby_channel', message
  end

  def unsubscribed
    # Any cleanup needed when channel is unsubscribed
    LobbyPresence.remove(current_user)
    stop_all_streams
  end
end
