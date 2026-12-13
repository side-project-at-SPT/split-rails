# GaaS（遊戲大廳服務）相關的暫存：
# - 我方房間 ↔ GaaS 房間的對應（1 小時過期）
# - 玩家連線時帶來的 GaaS auth0 token
# - 房間裡收集到的 token，結束對局時拿來呼叫 GaaS 的 endGame
module GaasSession
  ROOM_LINK_TTL = 1.hour

  module_function

  def link_room(room_id, gaas_room_id)
    redis.set(room_link_key(room_id), gaas_room_id)
    redis.expire(room_link_key(room_id), ROOM_LINK_TTL.to_i)
  end

  def gaas_room_id(room_id) = redis.get(room_link_key(room_id))

  def remember_user_token(user_id, token) = redis.set(user_token_key(user_id), token)
  def user_token(user_id) = redis.get(user_token_key(user_id))

  # 這把 key 沒有任何地方寫入，只在斷線時刪除；照原樣保留，R-2 時再決定去留
  def forget_used_token(user_id) = redis.del("used:#{user_id}:gaas_auth0_token")

  def add_room_token(room_id, token) = redis.rpush(room_tokens_key(room_id), token)
  def room_tokens(room_id) = redis.lrange(room_tokens_key(room_id), 0, -1)

  # 對局已在 GaaS 結束：清掉房間對應與收集到的 token
  def clear_room(room_id)
    redis.del(room_link_key(room_id))
    redis.del(room_tokens_key(room_id))
  end

  def room_link_key(room_id) = "gaas_room_id_of:#{room_id}"
  def room_tokens_key(room_id) = "room:#{room_id}:gaas_tokens"
  def user_token_key(user_id) = "user:#{user_id}:gaas_auth0_token"
  def redis = KeyValueStore.redis

  private_class_method :room_link_key, :room_tokens_key, :user_token_key, :redis
end
