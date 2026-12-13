# 所有 Redis 存取的唯一入口（Phase 5b R-1）。
# 每種用途包成一個類別，key 字串只出現在該類別裡。R-2 逐一把它們搬到 Postgres，R-4 再拿掉 Redis。
# 已搬走：RoomCountdown（rooms 表）、PlayerPresence（player_presences 表）
module KeyValueStore
  def self.redis = $redis # rubocop:disable Style/GlobalVars
end
