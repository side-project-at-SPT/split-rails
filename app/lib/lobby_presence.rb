# 大廳線上名單（LobbyChannel 訂閱期間）
module LobbyPresence
  KEY = 'lobby_channel_users'.freeze

  module_function

  def add(user)
    if user.is_a?(Visitor)
      redis.hset(KEY, user.id, user.name)
    else
      redis.hset(KEY, user, user)
    end
  end

  def remove(user)
    redis.hdel(KEY, user.is_a?(Visitor) ? user.id : user)
  end

  def online?(user_id) = redis.hexists(KEY, user_id)

  def redis = KeyValueStore.redis

  private_class_method :redis
end
