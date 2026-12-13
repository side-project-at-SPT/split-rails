# 開局倒數（Phase 7 S-4a）。
# 原本在 RoomChannel#ready 的 while 迴圈裡 sleep，倒數 5 秒期間佔住一條 ActionCable 執行緒；
# 改成 job，在 Solid Queue 的 worker 裡跑。前端收到的事件不變。
class GameStartCountdownJob < ApplicationJob
  queue_as :default

  def perform(room_id)
    room = Room.find_by(id: room_id)
    return if room.nil?

    countdown = room.game_start_countdown

    while room.status == 'starting'
      RoomChannel.broadcast_to(room, { event: 'game_start_in_seconds', seconds: room.start_in_seconds })
      room.countdown

      return if cancel_if_interrupted(room, countdown)
    end

    # 倒數被別人清掉（例如有人加入房間時取消）就不開局；原本迴圈結束後不檢查，照樣開局
    return unless countdown.finished?

    start_game(room)
  end

  private

  def cancel_if_interrupted(room, countdown)
    return false unless countdown.interrupted?

    countdown.cancel!
    RoomChannel.broadcast_to(room, { event: 'starting_game_is_cancelled' })
    true
  end

  def start_game(room)
    game = room.start_new_game
    room.players.reload.each(&:unready!)

    RoomChannel.broadcast_to(room, { event: 'game_started', game_id: game.id })
    RoomChannel.broadcast_to_lobby('game_started', room)

    # 輪到第一位玩家（AI 的話會直接走棋；S-4b 再改成 job）
    Domain::SplitGame::Command::Move.trigger_next_player(game:)
  end
end
