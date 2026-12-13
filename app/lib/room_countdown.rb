# 房間的開局倒數，以及「倒數被打斷」的旗標。
# 存在 rooms 表（Phase 5b R-2）：記開局時間，剩餘秒數用時間差算，不用每秒遞減。
# 一律直接查表、不經過 Room 物件——倒數迴圈與取消準備在不同連線上跑，要讀到最新值
class RoomCountdown
  def initialize(room_id)
    @room_id = room_id
  end

  def seconds
    starts_at = rooms.pick(:game_starts_at)
    return 0 unless starts_at

    [(starts_at - Time.current).ceil, 0].max
  end

  # 重新開始倒數時一併清掉舊的打斷旗標
  def start!(seconds:) = rooms.update_all(game_starts_at: seconds.seconds.from_now, game_start_interrupted: false)

  # 倒數已經走完（有開局時間且已經到了）；被 cancel! 清掉的不算
  def finished?
    starts_at = rooms.pick(:game_starts_at)
    starts_at.present? && starts_at <= Time.current
  end

  def interrupt! = rooms.update_all(game_start_interrupted: true)
  def interrupted? = rooms.pick(:game_start_interrupted) || false

  # 清掉打斷旗標與倒數
  def cancel! = rooms.update_all(game_starts_at: nil, game_start_interrupted: false)

  private

  def rooms = Room.where(id: @room_id)
end
