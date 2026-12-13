require 'rails_helper'

# GameChannel 是玩家實際下棋的入口——前端只走 WebSocket，不走 HTTP。
RSpec.describe GameChannel, type: :channel do
  let(:room_and_game) { create_game(players_number: 2) }
  let(:game) { room_and_game.last }
  let(:actor) { current_visitor(game) }
  let(:opponent) { Visitor.find(game.players.find { |p| p['id'] != actor.id }['id']) }

  describe '#subscribed / #unsubscribed' do
    it '訂閱該場對局' do
      stub_connection current_user: actor
      subscribe(game_id: game.id)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_for(game)
    end

    it '訂閱時把自己標記為連線中' do
      stub_connection current_user: actor
      subscribe(game_id: game.id)

      expect(PlayerPresence.connected?(game_id: game.id, player_id: actor.id)).to be true
    end

    it '取消訂閱時清掉連線標記' do
      stub_connection current_user: actor
      subscribe(game_id: game.id)
      unsubscribe

      expect(PlayerPresence.connected?(game_id: game.id, player_id: actor.id)).to be false
    end
  end

  describe '#place_stack' do
    before do
      stub_connection current_user: actor
      subscribe(game_id: game.id)
    end

    it '輪到自己時可以放置' do
      grid = any_empty_grid(game)

      expect { perform :place_stack, { 'x' => grid['x'], 'y' => grid['y'] } }
        .to change { game.reload.steps.count }.by(1)

      placed = game.reload.pastures.find { |g| g['x'] == grid['x'] && g['y'] == grid['y'] }
      expect(placed['stack']['amount']).to eq(Step::BaseStep::SHEEP_INITIAL_QUANTITY)
    end

    it '缺少必要參數時不做任何事' do
      expect { perform :place_stack, { 'x' => 0 } }
        .not_to(change { game.reload.steps.count })
    end

    it '座標不存在於地圖上時不做任何事' do
      expect { perform :place_stack, { 'x' => 999, 'y' => 999 } }
        .not_to(change { game.reload.steps.count })
    end
  end

  describe '#place_stack（不是自己的回合）' do
    it '不做任何事' do
      stub_connection current_user: opponent
      subscribe(game_id: game.id)
      grid = any_empty_grid(game)

      expect { perform :place_stack, { 'x' => grid['x'], 'y' => grid['y'] } }
        .not_to(change { game.reload.steps.count })
    end
  end

  describe '#split_stack' do
    before { advance_to_split_phase(game) }

    it '輪到自己時可以分割，且羊的總數守恆' do
      mover = current_visitor(game.reload)
      stub_connection current_user: mover
      subscribe(game_id: game.id)

      origin, target_x, target_y = any_split_action(game)
      color = origin['stack']['color']
      before_total = game.pastures_of_player_color(color).sum { |g| g['stack']['amount'] }

      perform :split_stack, {
        'origin_x' => origin['x'], 'origin_y' => origin['y'],
        'target_x' => target_x, 'target_y' => target_y,
        'target_amount' => 1
      }

      moved_to = game.reload.pastures.find { |g| g['x'] == target_x && g['y'] == target_y }
      expect(moved_to['stack']).to eq('color' => color, 'amount' => 1)
      expect(game.pastures_of_player_color(color).sum { |g| g['stack']['amount'] }).to eq(before_total)
    end

    it '不是自己的回合時不做任何事' do
      waiting = Visitor.find(game.reload.players.find { |p| p['id'] != game.current_player['id'] }['id'])
      stub_connection current_user: waiting
      subscribe(game_id: game.id)

      origin, target_x, target_y = any_split_action(game)

      expect do
        perform :split_stack, {
          'origin_x' => origin['x'], 'origin_y' => origin['y'],
          'target_x' => target_x, 'target_y' => target_y,
          'target_amount' => 1
        }
      end.not_to(change { game.reload.steps.count })
    end

    it '缺少必要參數時不做任何事' do
      mover = current_visitor(game.reload)
      stub_connection current_user: mover
      subscribe(game_id: game.id)

      expect { perform :split_stack, { 'origin_x' => 0, 'origin_y' => 0 } }
        .not_to(change { game.reload.steps.count })
    end
  end
end
