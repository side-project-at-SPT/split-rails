# Solid Cable 的訊息表（Phase 5b R-3）。
# 內容照 solid_cable 4.1 的 db/cable_schema.rb 樣板；因為不開獨立的 cable database，改成一般 migration 放在主資料庫
class CreateSolidCableMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :solid_cable_messages do |t|
      t.binary :channel, limit: 1024, null: false
      t.binary :payload, limit: 536_870_912, null: false
      t.datetime :created_at, null: false
      t.integer :channel_hash, limit: 8, null: false
      t.index :channel_hash
      t.index :created_at
    end
  end
end
