require 'rails_helper'

RSpec.describe GameResult, type: :model do
  def grid(col, row, color)
    { 'x' => col, 'y' => row, 'is_blocked' => true, 'stack' => { 'color' => color, 'amount' => 1 } }
  end

  let(:players) do
    [
      { 'id' => 1, 'color' => 'red', 'role' => 'guest' },
      { 'id' => 2, 'color' => 'blue', 'role' => 'ai' },
      { 'id' => 3, 'color' => 'green', 'role' => 'guest' }
    ]
  end

  describe '.compute' do
    it '佔格多的排前面；同分比最大相連區塊；兩者都同就並列' do
      pastures = [
        # red 3 格、全部相連
        grid(0, 0, 'red'), grid(1, 0, 'red'), grid(2, 0, 'red'),
        # blue 3 格、最大區塊 2（(5,5)-(5,6) 相連，(9,9) 單獨）
        grid(5, 5, 'blue'), grid(5, 6, 'blue'), grid(9, 9, 'blue'),
        # green 3 格、最大區塊 2，跟 blue 並列
        grid(7, 0, 'green'), grid(8, 0, 'green'), grid(7, 9, 'green'),
        grid(4, 4, 'blank')
      ]

      rows = described_class.compute(players:, pastures:).index_by { |r| r[:player_id] }

      expect(rows[1]).to include(occupied_count: 3, largest_group: 3, rank: 1, color: 'red')
      expect(rows[2]).to include(occupied_count: 3, largest_group: 2, rank: 2, role: 'ai')
      expect(rows[3]).to include(occupied_count: 3, largest_group: 2, rank: 2)
    end

    it '六角格的相鄰：(x+1, y-1) 相連、(x+1, y+1) 不相連' do
      expect(described_class.largest_group([grid(0, 1, 'red'), grid(1, 0, 'red')])).to eq(2)
      expect(described_class.largest_group([grid(0, 0, 'red'), grid(1, 1, 'red')])).to eq(1)
    end
  end

  describe '對局結束時寫入' do
    let(:room) { Room.create!(name: "result-#{SecureRandom.hex(4)}") }

    before do
      room.players << Array.new(2) { |i| Visitor.create!(name: "r#{i}-#{SecureRandom.hex(4)}", password: 'password') }
    end

    it '下到 game_over 時，每位玩家各有一筆結果，名次和盤面一致；重複呼叫不重複寫' do
      game = room.start_new_game(seed: 3)

      500.times do
        break if game.reload.game_phase == 'game_over'

        if game.game_phase == 'place_stack'
          target = game.pastures.find { |g| g['stack']['amount'].zero? }
          game.place_stack(target_x: target['x'], target_y: target['y'])
        else
          origin, tx, ty = Domain::SplitGame::Query::ShowAvailableSplitAction.new(game:).call.first
          game.split_stack(origin_x: origin['x'], origin_y: origin['y'], target_x: tx, target_y: ty, target_amount: 1)
          Domain::SplitGame::Turn.after_split(game:)
        end
      end

      expect(game.reload).to be_finished
      results = game.results.order(:rank)
      expect(results.map(&:player_id)).to match_array(game.players.map { |p| p['id'] })
      game.players.each do |player|
        owned = game.pastures.count { |g| g['stack']['color'] == player['color'] }
        expect(results.find_by(player_id: player['id']).occupied_count).to eq(owned)
      end
      expect(results.first.rank).to eq(1)

      expect { described_class.record!(game) }.not_to(change(described_class, :count))
    end

    it '同一位玩家在 players 裡出現兩次時只寫一筆，不會失敗' do
      game = room.start_new_game(seed: 1)
      game.update!(players: game.players + [game.players.first])

      expect { described_class.record!(game) }.to change(described_class, :count).by(2)
    end

    it '刪掉對局時結果一起刪' do
      game = room.start_new_game(seed: 1)
      described_class.record!(game)

      expect { game.destroy }.to change(described_class, :count).to(0)
    end
  end
end
