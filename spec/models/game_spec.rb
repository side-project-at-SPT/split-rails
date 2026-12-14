require 'rails_helper'

RSpec.describe Game, type: :model do
  # 以指定的盤面覆蓋目前狀態。stacks 形如 { [x, y] => [color, amount, :blocked] }
  def lay_out(game, cells, stacks)
    pastures = cells.map do |(x, y)|
      color, amount, flag = stacks[[x, y]]
      {
        'x' => x, 'y' => y,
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

  describe '.start!' do
    let(:room) { Room.create!(name: "spec-#{SecureRandom.hex(4)}") }
    let(:visitors) do
      Array.new(3) { |i| Visitor.create!(name: "p#{i}-#{SecureRandom.hex(4)}", password: 'password') }
    end

    before { room.players << visitors }

    it '玩家順序依 seed 輪轉、顏色各不相同，並產生地圖' do
      game = described_class.start!(room:, seed: 1)

      expect(game.players.map { |p| p['id'] }).to eq(room.players.to_a.rotate(1).map(&:id))
      expect(game.players.map { |p| p['color'] }.uniq.size).to eq(3)
      expect(game.current_player_index).to be_between(0, 2)
      expect(game.room).to eq(room)
      expect(game.pastures).not_to be_empty
    end

    # B-3 / B-4：同一個 seed 開兩次要是同一盤，地圖產生的兩種策略都要成立
    %w[1 2].each do |strategy|
      it "同一個 seed 開兩次，玩家順序、顏色、先手和地圖都一樣（MAP_GENERATE_STRATEGY=#{strategy}）" do
        stub_const('ENV', ENV.to_h.merge('MAP_GENERATE_STRATEGY' => strategy))
        snapshot = lambda do |game|
          [game.players, game.current_player_index, game.pastures.sort_by { |g| [g['x'], g['y']] }]
        end

        first = snapshot.call(described_class.start!(room:, seed: 42))
        srand(Random.new_seed) # 動一下全域亂數，結果不該跟著變
        second = snapshot.call(described_class.start!(room:, seed: 42))

        expect(second).to eq(first)
      end
    end

    it '先手依 seed 決定：兩人局、三人局換 seed 都會輪到不同的人先手；地圖初始化不換人' do
      expect((1..20).map { |seed| described_class.start!(room:, seed:).current_player['id'] }.uniq.size).to eq(3)

      two = Room.create!(name: "two-#{SecureRandom.hex(4)}").tap { |r| r.players << visitors.first(2) }
      expect((1..20).map { |seed| two.start_new_game(seed:).current_player['id'] }.uniq.size).to eq(2)

      # 先手就是開局時抽到的那位：先抽顏色、再抽先手，地圖初始化之後沒有被往後推
      rng = Random.new(5)
      Game::PLAYER_COLORS.shuffle(random: rng)
      expect(described_class.start!(room:, seed: 5).current_player_index).to eq(rng.rand(3))
    end

    it '不同 seed 開出來的地圖不同' do
      maps = [1, 2].map { |seed| described_class.start!(room:, seed:).pastures.map { |g| [g['x'], g['y']] }.sort }

      expect(maps.first).not_to eq(maps.last)
    end

    it '開局不會動到全域亂數（B-4：原本 srand(seed) 會重設整個 process 的亂數）' do
      srand(1234)
      expected = Array.new(3) { rand(1_000_000) }

      srand(1234)
      described_class.start!(room:, seed: 42)

      expect(Array.new(3) { rand(1_000_000) }).to eq(expected)
    end

    it '開局的 seed 存在 game 上；Room#start_new_game 沒給 seed 時每局抽新的' do
      expect(described_class.start!(room:, seed: 42).seed).to eq(42)

      seeds = Array.new(3) { room.start_new_game.seed }
      expect(seeds).to all(be_present)
      expect(seeds.uniq.size).to eq(3)
    end

    # PR #32 review：room.players 沒有 ORDER BY，Postgres 照實體順序回傳，
    # 準備／取消準備改到 visitors_rooms 那一列時順序就會變。實體順序在測試裡控制不了，
    # 所以直接確認：不管拿到的成員是什麼順序，同一個 seed 排出來的都一樣
    it '房間成員不論以什麼順序傳進來，同一個 seed 排出的順序和顏色都一樣' do
      expected = described_class.build_players(visitors, seed: 42)

      [visitors.reverse, visitors.rotate(1)].each do |shuffled|
        expect(described_class.build_players(shuffled, seed: 42)).to eq(expected)
      end
    end
  end

  describe '#split_stack' do
    let(:game) { create_game(players_number: 2).last }
    let(:my_color) { game.current_player['color'] }
    let(:cells) { [[0, 0], [1, 0], [2, 0]] }

    it '原地的堆已被包圍時回傳錯誤，而不是拋例外' do
      lay_out(game, cells, { [0, 0] => [my_color, 4, :blocked] })

      result = nil
      expect { result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 0, target_amount: 1) }
        .not_to raise_error

      expect(result.errors.full_messages)
        .to include('You can only split a stack in a non-blocked pasture')
    end

    it '原地不存在時回傳錯誤' do
      lay_out(game, cells, {})

      result = game.split_stack(origin_x: 99, origin_y: 99, target_x: 2, target_y: 0, target_amount: 1)

      expect(result.errors.full_messages).to include('The original pasture is not found')
    end

    it '原地不是自己的堆時回傳錯誤' do
      opponent = (game.players.map { |p| p['color'] } - [my_color]).first
      lay_out(game, cells, { [0, 0] => [opponent, 4] })

      result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 0, target_amount: 1)

      expect(result.errors.full_messages).to include('You can only split your own stack')
    end

    describe '移動合法性（B-6）' do
      # 一條直線 (0,0)～(3,0)，外加一格不在同一直線上的 (2,1)
      let(:cells) { [[0, 0], [1, 0], [2, 0], [3, 0], [2, 1]] }
      let(:path_error) { 'The path between the original grid and the destination grid should be continuous' }

      before { lay_out(game, cells, { [0, 0] => [my_color, 4] }) }

      it '直線滑到底的那一格可以' do
        result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 3, target_y: 0, target_amount: 1)

        expect(result.errors).to be_empty
      end

      it '停在半路不行（後面還有空地）' do
        result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 1, target_y: 0, target_amount: 1)

        expect(result.errors.full_messages).to include(path_error)
      end

      it '跳到不在直線上的空地不行' do
        result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 1, target_amount: 1)

        expect(result.errors.full_messages).to include(path_error)
      end
    end

    it '原地只剩一隻時回傳錯誤' do
      lay_out(game, cells, { [0, 0] => [my_color, 1] })

      result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 0, target_amount: 1)

      expect(result.errors.full_messages)
        .to include('You can only split a stack with more than 1 sheep')
    end
  end

  describe '#random_split_stack' do
    let(:game) { create_game(players_number: 2).last }
    let(:cells) { [[0, 0], [1, 0], [2, 0]] }

    # 重構前：沒有可分割的堆時把 nil 傳給 Step::Split，一讀 original_grid['x'] 就 NoMethodError
    it '沒有可分割的堆時回傳錯誤，而不是拋例外' do
      lay_out(game, cells, { [0, 0] => [game.current_player['color'], 1] })

      result = nil
      expect { result = game.random_split_stack }.not_to raise_error

      expect(result.errors.full_messages).to include('The original pasture is not found')
    end
  end
end
