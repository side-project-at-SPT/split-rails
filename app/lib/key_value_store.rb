# 所有 Redis 存取的唯一入口（Phase 5b R-1）。
# 每種用途包成一個類別，key 字串只出現在該類別裡。R-2 逐一把它們搬到 Postgres，R-4 再拿掉 Redis。
# 已搬走：RoomCountdown（rooms 表）、PlayerPresence、LobbyPresence（各自的表）、
# 地圖產生策略旗標（環境變數 MAP_GENERATE_STRATEGY）。只剩 GaasSession——GaaS 先不處理
module KeyValueStore
  def self.redis = $redis # rubocop:disable Style/GlobalVars
end
