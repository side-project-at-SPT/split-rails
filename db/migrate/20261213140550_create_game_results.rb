# 對局結果（Phase 7）：每局每位玩家一列，對局正常結束（game_over）時寫入
class CreateGameResults < ActiveRecord::Migration[8.1]
  def change
    create_table :game_results do |t|
      t.references :game, null: false, foreign_key: { on_delete: :cascade }
      # 不設 FK：訪客帳號之後可能被清掉，戰績留著
      t.bigint :player_id, null: false
      t.string :color, null: false
      t.string :role, null: false
      t.integer :occupied_count, null: false
      t.integer :largest_group, null: false
      t.integer :rank, null: false
      t.timestamps
    end
    add_index :game_results, %i[game_id player_id], unique: true
    add_index :game_results, :player_id
  end
end
