# 玩家連線狀態從 Redis 搬到 Postgres（Phase 5b R-2）。
# 「1 小時過期」改成存連線時間、查詢時比對，不靠排程清理
class CreatePlayerPresences < ActiveRecord::Migration[8.1]
  def change
    create_table :player_presences do |t|
      t.references :game, null: false, foreign_key: { on_delete: :cascade }
      t.references :player, null: false, foreign_key: { to_table: :visitors, on_delete: :cascade }, index: false
      t.datetime :connected_at, null: false
    end
    add_index :player_presences, %i[game_id player_id], unique: true
  end
end
