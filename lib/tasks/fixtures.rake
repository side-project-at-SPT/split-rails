# 產生 characterization test 用的對局逐步快照。
#
# 規則引擎（Step::Play / Step::Split）是整個專案最核心也最難用單元測試涵蓋的
# 部分——它的行為散在 is_blocked 重算、玩家輪替、結束判定等好幾處。與其補一堆
# 人工案例，不如直接把「真實對局的每一步」錄下來當基準：
#
#     pastures_before + action  ==>  pastures_after
#
# 之後不論是升級 Rails、重構 Step、還是把規則搬到別的語言重寫，
# 都可以拿這份 fixture 驗證行為沒有改變。
#
# 用法：
#   docker compose -f docker-compose.dev.yml run --rm \
#     -e RAILS_ENV=test app bin/rails fixtures:game_transitions
module GameTransitionRecorder
  MAX_STEPS = 500

  # [seed, 玩家數]
  SCENARIOS = [[1, 2], [2, 2], [3, 3], [4, 4]].freeze

  module_function

  def build_room(players_number)
    room = Room.create!(name: "fixture-#{SecureRandom.hex(4)}")
    players_number.times do
      room.players << Visitor.create!(
        name: "fixture-#{SecureRandom.hex(6)}",
        password: SecureRandom.alphanumeric(16)
      )
    end
    room
  end

  # 放置階段：從地圖邊緣的空格挑一格
  def place_one(game, rng)
    candidates = placeable_grids(game)
    return :no_move if candidates.empty?

    grid = candidates[rng.rand(candidates.size)]
    report(game.place_stack(target_x: grid['x'], target_y: grid['y']))
  end

  def placeable_grids(game)
    boundary = Domain::SplitGame::Query::ShowBoundary.new(game:).call
    empty = game.pastures.select { |g| g['stack']['amount'].zero? }
    empty.select { |g| boundary.any? { |bx, by, _| bx == g['x'] && by == g['y'] } }
  end

  # 分割階段：從合法動作清單挑一個。分割數量也隨機（不是固定 amount / 2），
  # 這樣才能涵蓋到「分幾隻」這一維。
  def split_one(game, rng)
    actions = Domain::SplitGame::Query::ShowAvailableSplitAction.new(game:).call
    return :no_move if actions.empty?

    origin, target_x, target_y = actions[rng.rand(actions.size)]
    amount = origin['stack']['amount']

    report(
      game.split_stack(
        origin_x: origin['x'], origin_y: origin['y'],
        target_x:, target_y:,
        target_amount: 1 + rng.rand(amount - 1) # 1 .. amount-1，原地至少留一隻
      )
    )
  end

  def report(result)
    result.errors.any? ? result.errors.full_messages : :ok
  end

  def play_one_game(seed, players_number)
    rng = Random.new(seed)
    game = build_room(players_number).start_new_game(seed:)

    MAX_STEPS.times do
      result = case game.reload.game_phase
               when 'place_stack' then place_one(game, rng)
               when 'split_stack' then split_one(game, rng)
               end
      break if result.nil? || result == :no_move # nil 代表 game_over / game_interrupted
      raise "步驟失敗 (seed=#{seed}): #{result.inspect}" unless result == :ok
    end

    game
  end

  def run
    SCENARIOS.map do |seed, players_number|
      game = play_one_game(seed, players_number)
      steps = GameTransitionWriter.record_steps(game)
      puts "  seed=#{seed} players=#{players_number} steps=#{steps.size} 結束狀態=#{game.game_phase}"

      # NOTE: 顏色分配目前不吃 seed（見 B-3），所以每次重新產生都會不同。
      #       replay 時一律使用這裡錄下來的實際玩家資料。
      { seed:, players_number:, players: game.players, steps: }
    end
  end
end

# 快照的編碼與輸出。與「播放對局」是不同的職責，因此分開。
module GameTransitionWriter
  OUTPUT = 'spec/fixtures/game_transitions.json'.freeze
  PASTURE_FORMAT = 'x,y,is_blocked,color,amount'.freeze

  module_function

  # 每格盤面壓成一行字串。巢狀物件的完整寫法會讓檔案膨脹到 1 MB 以上且
  # diff 無法閱讀；壓成字串後每格一行，既小又能逐格看出改了什麼。
  # 解碼在 spec/support/game_transition_fixture.rb。
  def encode_pasture(grid)
    [
      grid['x'],
      grid['y'],
      grid['is_blocked'] ? 1 : 0,
      grid['stack']['color'],
      grid['stack']['amount']
    ].join(',')
  end

  def record_steps(game)
    game.steps.order(:step_number).map do |step|
      {
        step_number: step.step_number,
        step_type: step.step_type,
        game_phase: step.game_phase,
        current_player_index: step.current_player_index,
        action: step.action,
        pastures: step.pastures.map { |g| encode_pasture(g) }
      }
    end
  end

  def write(games)
    path = Rails.root.join(OUTPUT)
    path.dirname.mkpath
    path.write("#{JSON.pretty_generate(payload_for(games))}\n")

    total = games.sum { |g| g[:steps].size }
    puts "已寫入 #{OUTPUT}（#{games.size} 場、共 #{total} 步、#{path.size / 1024} KB）"
  end

  def payload_for(games)
    {
      generated_at: Time.current.utc.iso8601,
      ruby_version: RUBY_VERSION,
      rails_version: Rails.version,
      note: '由 rake fixtures:game_transitions 產生。行為若有意改變才需要重新產生，' \
            '且重新產生後的 diff 必須逐項確認。',
      pasture_format: PASTURE_FORMAT,
      games:
    }
  end
end

namespace :fixtures do
  desc '播放數場對局並錄下每一步的盤面快照，輸出到 spec/fixtures/game_transitions.json'
  task game_transitions: :environment do
    puts '產生對局快照…'
    GameTransitionWriter.write(GameTransitionRecorder.run)
  end
end
