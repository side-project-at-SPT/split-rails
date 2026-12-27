class RoomChannel < ApplicationCable::Channel
  def subscribed
    begin
      _decoded_token = Api::JsonWebToken.decode(params[:token])
    rescue JWT::VerificationError, JWT::DecodeError => e
      Rails.logger.error { "Error decoding the token: #{e.message}" }
      transmit({ error: 'Invalid token' })
      reject
      return
    end

    room = Room.find_by(id: params[:room_id])

    if room.nil?
      reject
      return
    end

    stream_for(room)

    # 開局時的名單不會隨斷線改變，讓原玩家重連，其餘訂閱者只旁觀。
    game = room.games.last
    return if game&.on_going? && game.players.none? { |player| player['id'] == current_user.id }

    room_join_with(room, current_user)
  end

  # 房間的 action（包括 receive 廣播）只開放給透過這個訂閱入房的玩家。
  def perform_action(data)
    super if @joined_room_id
  end

  def unsubscribed
    stop_all_streams
    return unless @joined_room_id

    room = Room.find_by(id: @joined_room_id)

    if room.nil?
      Rails.logger.debug('Room not found')
      return
    end

    room_leave_with(room, current_user)
  end

  def receive(data)
    broadcast_to(Room.find_by(id: params[:room_id]), data)
  end

  def set_character(data)
    room = Room.find_by(id: params[:room_id])

    reject and return if room.nil?
    reject and return if room.players.exclude?(current_user)

    character = data['character']

    Rails.logger.debug { "Character: #{character}" }

    current_user.character = character
    current_user.save

    dispatch_to_room('room_updated', room)
  end

  def cancel_ready
    room = Room.find_by(id: params[:room_id])

    reject and return if room.nil?
    reject and return if room.players.exclude?(current_user)

    current_user.unready!

    dispatch_to_room('room_updated', room)

    # there is game starting
    return unless room.start_in_seconds.positive?

    # interrupt starting game
    room.game_start_countdown.interrupt!
  end

  def ready
    room = Room.find_by(id: params[:room_id])

    reject and return if room.nil?
    reject and return if room.players.exclude?(current_user)

    current_user.reload.ready!

    dispatch_to_room('room_updated', room)

    starts_at = room.start_countdown_if_ready
    return unless starts_at

    dispatch_to_lobby('game_is_starting', room)

    # 倒數與開局在 job 裡跑（一秒一個 job），不佔住 ActionCable 的執行緒（Phase 7 S-4a）
    GameStartCountdownJob.perform_later(room.id, starts_at)
  end

  def close_game
    room = Room.find_by(id: @joined_room_id)
    return unless room&.players&.include?(current_user)

    game = room.games.last
    return unless game&.on_going?

    game.close
    game.room.players.each { |player| player.reload.unready! }

    broadcast_to(room, { event: 'game_closed' })
    Rails.logger.debug("Game Status: #{room.status}")
    dispatch_to_lobby('game_closed', room)
  end

  # https://stackoverflow.com/questions/39815216/how-to-terminate-subscription-to-an-actioncable-channel-from-server
  def kick_player(data)
    room = Room.find_by(id: params[:room_id])

    reject and return if room.nil?
    reject and return unless current_user.owner_of?(room)

    kicked_player = Visitor.find_by(id: data['player_id'])
    reject and return if kicked_player.nil?

    VisitorsRoom.where(room:, visitor: kicked_player).destroy_all

    dispatch_to_room('room_updated', room)
    dispatch_to_lobby('leave_room', room)

    ActionCable.server.remote_connections.where(current_user: kicked_player).disconnect
  end

  # GameStartCountdownJob 也要通知大廳，所以做成類別方法
  def self.broadcast_to_lobby(event, room)
    ActionCable
      .server
      .broadcast(
        'lobby_channel',
        {
          event:,
          room:
          {
            id: room.id,
            name: room.name,
            owner_id: room.owner_id,
            players: room.players.map do |player|
                       {
                         id: player.id,
                         nickname: player.nickname,
                         character: player.character,
                         is_ready: player.ready?,
                         role: player.role,
                         is_owner: player.id == room.owner_id
                       }
                     end
          },
          status: room.status
        }
      )
  end

  private

  def room_join_with(room, player)
    reject and return if room.players.include?(player)

    room.players << player
    @joined_room_id = room.id

    dispatch_to_room('room_updated', room)
    dispatch_to_lobby('join_room', room)
    interrupt_start_game
  end

  def room_leave_with(room, player)
    room.players.delete(player)

    dispatch_to_room('room_updated', room)
    dispatch_to_lobby('leave_room', room)
  end

  # 倒數被打斷就取消並通知房間，回傳 true（有人加入房間時呼叫；倒數中的檢查在 GameStartCountdownJob）
  def interrupt_start_game
    room = current_user.room
    countdown = room.game_start_countdown
    return false unless countdown.interrupted?

    countdown.cancel!

    broadcast_to(room, { event: 'starting_game_is_cancelled' })
    true
  end

  def dispatch_to_lobby(event, room)
    self.class.broadcast_to_lobby(event, room)
  end

  def dispatch_to_room(event, room)
    players = room.players.map do |rp|
      {
        id: rp.id,
        nickname: rp.nickname,
        character: rp.character,
        is_ready: rp.ready?,
        role: rp.role,
        is_owner: rp.id == room.owner_id
      }
    end

    broadcast_to(room, { event:, owner_id: room.owner_id, players:, status: room.status })
  end
end
