require 'rails_helper'

RSpec.describe Domain::SplitGame::Query do
  # 玩家顏色由 Room#generate_players 的 `COLOR.shuffle` 決定，而那個 shuffle
  # 不吃 seed（見 docs/migration-plan.md 的 B-3），所以顏色每次都不一樣。
  # 測試一律從 game 讀出實際顏色，不硬編碼 'red' / 'blue'。
  let(:room) { Room.create!(name: SecureRandom.hex) }
  let(:player1) { Visitor.create!(name: "p1-#{SecureRandom.hex(4)}", password: 'password') }
  let(:player2) { Visitor.create!(name: "p2-#{SecureRandom.hex(4)}", password: 'password') }
  let(:game) do
    room.players << player1 << player2
    room.start_new_game(seed: 1)
  end

  let(:my_color) { game.current_player['color'] }
  let(:opponent_color) { (game.players.map { |p| p['color'] } - [my_color]).first }

  describe '::ShowBoundary' do
    # 地圖由 Step::InitializeMapBySystem 的 `srand(seed)` 決定，seed 相同就是同一張，
    # 所以這裡可以對固定座標做斷言。
    #
    # 回傳值是 Set，元素為 [x, y, depth]。
    let(:expected_boundary) do
      Set.new(
        [[0, 4, 0], [1, 4, 0], [1, 5, 0], [2, 5, 0], [3, 5, 0], [3, 6, 0],
         [2, 7, 0], [3, 7, 0], [4, 6, 0], [5, 6, 0], [4, 5, 0], [5, 4, 0],
         [6, 3, 0], [7, 3, 0], [8, 2, 0], [7, 2, 0], [6, 2, 0], [6, 1, 0],
         [7, 0, 0], [6, 0, 0], [5, 0, 0], [5, 1, 0], [4, 2, 0], [3, 2, 0],
         [2, 3, 0]]
      )
    end

    it 'shows the boundary of the generated map' do
      expect(described_class::ShowBoundary.new(game:).call).to eq(expected_boundary)
    end

    it 'returns only grids that exist on the map' do
      on_map = game.game_data['pastures'].map { |g| [g['x'], g['y']] }.to_set

      described_class::ShowBoundary.new(game:).call.each do |x, y, _depth|
        expect(on_map).to include([x, y])
      end
    end
  end

  describe '::ShowAvailableSplitAction' do
    # 刻意用一張形狀簡單到可以手算的地圖：
    #
    #   (0,0) (1,0) (2,0) (3,0)   ← 方向 [1, 0] 的一直線
    #   (0,1)                     ← 方向 [0, 1] 的分支
    #
    # 其餘四個方向都出界，所以每個測試的預期結果都能一眼驗證。
    let(:cells) { [[0, 0], [1, 0], [2, 0], [3, 0], [0, 1]] }

    # stacks 形如 { [x, y] => [color, amount, :blocked] }，未列出的格子視為空地。
    def lay_out(game, stacks)
      pastures = cells.map do |(x, y)|
        color, amount, flag = stacks[[x, y]]
        {
          'x' => x,
          'y' => y,
          'is_blocked' => flag == :blocked,
          'stack' => { 'color' => color || 'blank', 'amount' => amount || 0 }
        }
      end

      game.steps << GameStep.new(
        game:,
        step_number: game.steps.last.step_number + 1,
        step_type: 'split_stack',
        current_player_index: game.current_player_index,
        pastures:,
        game_phase: 'split_stack'
      )
      game
    end

    # 把回傳的 [origin_grid, x, y] 壓成好讀好比對的形式
    def actions_for(game)
      described_class::ShowAvailableSplitAction.new(game:).call
        .map { |origin, x, y| [[origin['x'], origin['y']], [x, y]] }
        .sort
    end

    it 'slides to the far end of each open direction' do
      lay_out(game, { [0, 0] => [my_color, 4] })

      # [1, 0] 方向一路滑到 (3,0)；[0, 1] 方向只有 (0,1) 一格。
      # 其餘四個方向出界，不產生動作。
      expect(actions_for(game)).to eq(
        [
          [[0, 0], [0, 1]],
          [[0, 0], [3, 0]]
        ]
      )
    end

    it 'stops in front of an occupied grid' do
      lay_out(game, { [0, 0] => [my_color, 4], [2, 0] => [opponent_color, 3] })

      # (2,0) 有羊，所以 [1, 0] 方向只能停在 (1,0)
      expect(actions_for(game)).to eq(
        [
          [[0, 0], [0, 1]],
          [[0, 0], [1, 0]]
        ]
      )
    end

    it 'ignores stacks that belong to the opponent' do
      lay_out(game, { [0, 0] => [opponent_color, 4] })

      expect(actions_for(game)).to be_empty
    end

    it 'returns nothing when the current player has no stack on the map' do
      lay_out(game, {})

      expect(actions_for(game)).to be_empty
    end

    it 'returns nothing when every direction is blocked' do
      lay_out(
        game,
        {
          [0, 0] => [my_color, 4],
          [1, 0] => [opponent_color, 2],
          [0, 1] => [opponent_color, 2]
        }
      )

      expect(actions_for(game)).to be_empty
    end

    # --- 以下兩個記錄 B-8，目前為已知 bug ---------------------------------
    #
    # ShowAvailableSplitAction 只用顏色過濾，沒有檢查 amount > 1 也沒有檢查
    # is_blocked，因此會產生不合法的動作。Domain::SplitGame::Command::Split
    # 用 `available_split_actions.sample` 挑動作，抽中這種動作時
    # Game#split_stack 會回傳 error，而 handle_split_stack_result 只 log 就
    # return，不會觸發下一位玩家 —— 遊戲會卡住。
    #
    # 修好後這兩個 pending 會自動變成失敗（RSpec 對意外通過的 pending 會報錯），
    # 屆時移除 pending 這一行即可。

    it 'does not offer a stack that has only one sheep' do
      pending 'B-8: ShowAvailableSplitAction 未檢查 amount > 1'

      lay_out(game, { [0, 0] => [my_color, 1] })

      # 分割必須在原地至少留一隻，所以 1 隻的堆不可能分割
      expect(actions_for(game)).to be_empty
    end

    it 'does not offer a stack that is already blocked' do
      pending 'B-8: ShowAvailableSplitAction 未檢查 is_blocked'

      lay_out(game, { [0, 0] => [my_color, 1, :blocked] })

      expect(actions_for(game)).to be_empty
    end
  end
end
