# 所有 Redis 存取的唯一入口（Phase 5b R-1）。
# 每種用途包成一個類別（RoomCountdown、PlayerPresence、LobbyPresence、GaasSession、MapGenerateStrategyFlag），
# key 字串只出現在該類別裡。R-2 會逐一把它們的後端換成 Postgres，R-4 再拿掉 Redis。
module KeyValueStore
  def self.redis = $redis # rubocop:disable Style/GlobalVars
end
