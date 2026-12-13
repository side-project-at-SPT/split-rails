# 玩家是否連在某場對局上（GameChannel 訂閱期間）。
# 超過 TTL 沒有重新連線就視為離線：查詢時比對 connected_at，不靠排程清理
class PlayerPresence < ApplicationRecord
  TTL = 1.hour

  belongs_to :game
  belongs_to :player, class_name: 'Visitor'

  scope :fresh, -> { where(connected_at: TTL.ago..) }

  class << self
    def join!(game_id:, player_id:)
      upsert({ game_id:, player_id:, connected_at: Time.current }, unique_by: %i[game_id player_id])
    end

    def leave!(game_id:, player_id:) = where(game_id:, player_id:).delete_all
    def connected?(game_id:, player_id:) = fresh.exists?(game_id:, player_id:)
  end
end
