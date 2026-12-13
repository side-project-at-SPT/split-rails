# 大廳線上名單從 Redis 搬到 Postgres（Phase 5b R-2）：訂閱 LobbyChannel 期間有一筆
class CreateLobbyPresences < ActiveRecord::Migration[8.1]
  def change
    create_table :lobby_presences do |t|
      t.references :visitor, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.datetime :created_at, null: false
    end
  end
end
