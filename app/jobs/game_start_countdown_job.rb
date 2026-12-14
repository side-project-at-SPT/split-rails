# 開局倒數（Phase 7 S-4a）。
# 原本在 RoomChannel#ready 的 while 迴圈裡 sleep，佔住一條 ActionCable 執行緒 5 秒；
# 改成一秒一個 job：每個 job 廣播剩餘秒數、排下一個，不在 worker 裡 sleep（PR #32 review）。
# 前端收到的事件不變：game_start_in_seconds（5→1）、game_started、starting_game_is_cancelled。
#
# 每個 job 帶著這一輪的開局時間（RoomCountdown#start! 的回傳值）。
# 倒數被取消、已經開局、或換成新一輪時，房間上的時間對不上，舊的 job 直接結束
class GameStartCountdownJob < ApplicationJob
  queue_as :default

  # 開局時間過了這麼久才執行到（worker 卡住或沒在跑），就取消這一輪，不在玩家沒預期的時候突然開局
  LATE_LIMIT = 10.seconds

  def perform(room_id, starts_at)
    room = Room.find_by(id: room_id)
    return if room.nil?

    countdown = room.game_start_countdown
    return unless countdown.starts_at == starts_at

    seconds = countdown.seconds
    if countdown.interrupted? || (seconds.zero? && !startable?(room, starts_at))
      cancel(room, countdown, starts_at)
    elsif seconds.positive?
      tick(room, starts_at, seconds)
    else
      finish(room, countdown, starts_at)
    end
  end

  private

  # 時間到了還要確認：沒有晚太久、仍然全員準備（倒數中有人加入、離開都會讓這裡不成立）
  def startable?(room, starts_at)
    Time.current <= starts_at + LATE_LIMIT && room.everyone_ready?
  end

  # 下一個 job 排在「剩 seconds - 1 秒」的那一刻，最後一個排在開局時間
  def tick(room, starts_at, seconds)
    RoomChannel.broadcast_to(room, { event: 'game_start_in_seconds', seconds: })
    self.class.set(wait_until: starts_at - (seconds - 1).seconds).perform_later(room.id, starts_at)
  end

  # 領到這一輪的 job 才開局；剛好在領之前被打斷的就取消
  def finish(room, countdown, starts_at)
    if countdown.claim!(starts_at)
      start_game(room)
    elsif countdown.interrupted?
      cancel(room, countdown, starts_at)
    end
  end

  def cancel(room, countdown, starts_at)
    return unless countdown.cancel!(starts_at)

    RoomChannel.broadcast_to(room, { event: 'starting_game_is_cancelled' })
  end

  def start_game(room)
    game = room.start_new_game
    room.players.reload.each(&:unready!)

    RoomChannel.broadcast_to(room, { event: 'game_started', game_id: game.id })
    RoomChannel.broadcast_to_lobby('game_started', room)

    # 輪到第一位玩家；是 AI 的話會排 AiMoveJob
    Domain::SplitGame::Command::Move.trigger_next_player(game:)
  end
end
