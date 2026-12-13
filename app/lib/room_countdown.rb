# 房間的開局倒數，以及「倒數被打斷」的旗標
class RoomCountdown
  def initialize(room_id)
    @room_id = room_id
  end

  def seconds = redis.get(seconds_key).to_i
  def start!(seconds:) = redis.set(seconds_key, seconds)
  def tick! = redis.decr(seconds_key)

  def interrupt! = redis.set(interrupted_key, true)
  def interrupted? = redis.get(interrupted_key).present?

  # 清掉打斷旗標與倒數
  def cancel!
    redis.del(interrupted_key)
    redis.del(seconds_key)
  end

  private

  def redis = KeyValueStore.redis
  def seconds_key = "room_#{@room_id}:game_start_in_seconds"
  def interrupted_key = "room_#{@room_id}:start_game_interrupted"
end
