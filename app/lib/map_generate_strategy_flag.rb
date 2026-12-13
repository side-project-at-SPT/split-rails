# 地圖產生策略的切換旗標（Step::InitializeMapBySystem 用）；沒設時回傳 nil
module MapGenerateStrategyFlag
  KEY = 'flag_map_generate_strategy'.freeze

  def self.value = KeyValueStore.redis.get(KEY)
end
