# 每局開局用的 seed（PR #32 review）：同一個 seed 開出同一盤，存下來才能重現
class AddSeedToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :seed, :bigint
  end
end
