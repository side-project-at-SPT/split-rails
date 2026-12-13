# 玩家是否連在某場對局上（GameChannel 訂閱期間；1 小時沒更新視為離線）
class PlayerPresence
  TTL = 1.hour

  def initialize(game_id:, player_id:)
    @key = "game_#{game_id}:#{player_id}:connected"
  end

  def join! = redis.set(@key, true, ex: TTL.to_i)
  def leave! = redis.del(@key)
  def connected? = redis.get(@key).present?

  private

  def redis = KeyValueStore.redis
end
