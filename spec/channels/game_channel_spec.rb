require 'rails_helper'

# GameChannel 是玩家實際下棋的入口——前端只走 WebSocket，不走 HTTP。
RSpec.describe GameChannel, type: :channel do
  let(:room_and_game) { create_game(players_number: 2) }
  let(:game) { room_and_game.last }
  let(:actor) { current_visitor(game) }
  let(:opponent) { Visitor.find(game.players.find { |p| p['id'] != actor.id }['id']) }

  describe '#subscribed' do
    it '訂閱該場對局' do
      stub_connection current_user: actor
      subscribe(game_id: game.id)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_for(game)
    end
  end

  describe '#place_stack' do
    before do
      stub_connection current_user: actor
      subscribe(game_id: game.id)
    end

    # B-10：成功移動後，channel 無條件呼叫 Domain::SplitGame::Command::Move
    # 觸發「下一位玩家」，但 Move#initialize 只接受 role 為 ai / test_dummy
    # 的玩家，人對人的對局每一步都會拋 NotAiPlayerError。
    # 移動本身已經存檔、事件也已廣播，炸的是之後那一行。
    it '輪到自己時可以放置' do
      pending 'B-10: 人對人的對局在成功移動後會拋 NotAiPlayerError'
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

    # B-10：成功移動後，channel 無條件呼叫 Domain::SplitGame::Command::Move
    # 觸發「下一位玩家」，但 Move#initialize 只接受 role 為 ai / test_dummy
    # 的玩家，人對人的對局每一步都會拋 NotAiPlayerError。
    # 移動本身已經存檔、事件也已廣播，炸的是之後那一行。
    it '輪到自己時可以分割，且羊的總數守恆' do
      pending 'B-10: 人對人的對局在成功移動後會拋 NotAiPlayerError'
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
