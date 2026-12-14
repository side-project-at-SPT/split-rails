# 房間的開局倒數，以及「倒數被打斷」的旗標。
# 存在 rooms 表（Phase 5b R-2）：記開局時間，剩餘秒數用時間差算，不用每秒遞減。
# 一律直接查表、不經過 Room 物件——倒數的 job 與取消準備在不同的執行緒跑，要讀到最新值。
#
# 開局時間同時是「這一輪倒數」的識別：GameStartCountdownJob 帶著它，時間對不上就是過時的 job。
# 開始、領走、取消都是帶條件的單一 UPDATE，同時發生時只有一方會成功（PR #32 review）
class RoomCountdown
  def initialize(room_id)
    @room_id = room_id
  end

  def starts_at = rooms.pick(:game_starts_at)

  def seconds
    at = starts_at
    return 0 unless at

    [(at - Time.current).ceil, 0].max
  end

  # 沒在倒數時（沒有開局時間，或那個時間已經過了）才開始，並清掉舊的打斷旗標。
  # 回傳開局時間；已經在倒數就回傳 nil——兩個人同時按準備，只會開始一輪
  def start!(seconds:)
    now = Time.current
    at = (now + seconds).floor(6) # 資料庫只存到微秒；job 拿這個值比對，要和存進去的一樣
    idle = rooms.where(game_starts_at: nil).or(rooms.where(game_starts_at: ..now))
    at if idle.update_all(game_starts_at: at, game_start_interrupted: false).positive?
  end

  # 倒數時間到、沒被打斷時把這一輪「領走」（清掉開局時間），回傳有沒有領到。
  # 同一輪只有一個 job 領得到，領到的才開局；重複或重跑的 job 領不到
  def claim!(at)
    rooms.where(game_starts_at: at, game_start_interrupted: false).update_all(game_starts_at: nil).positive?
  end

  def interrupt! = rooms.update_all(game_start_interrupted: true)
  def interrupted? = rooms.pick(:game_start_interrupted) || false

  # 清掉打斷旗標與倒數，回傳有沒有清到。給 at 時只清那一輪（已經換成新一輪就不動）
  def cancel!(at = nil)
    scope = at ? rooms.where(game_starts_at: at) : rooms
    scope.update_all(game_starts_at: nil, game_start_interrupted: false).positive?
  end

  private

  def rooms = Room.where(id: @room_id)
end
