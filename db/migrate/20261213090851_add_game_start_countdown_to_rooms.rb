# 開局倒數從 Redis 搬到 rooms（Phase 5b R-2）：
# game_starts_at 存開局時間，剩餘秒數用時間差算；game_start_interrupted 是「倒數被取消」旗標
class AddGameStartCountdownToRooms < ActiveRecord::Migration[8.1]
  def change
    change_table :rooms, bulk: true do |t|
      t.datetime :game_starts_at
      t.boolean :game_start_interrupted, null: false, default: false
    end
  end
end
