require 'rails_helper'
require_relative '../support/game_transition_fixture'

# Characterization test：用真實對局的逐步快照，驗證規則引擎的行為沒有改變。
#
#     pastures_before + action  ==>  pastures_after
#
# 規則引擎（Step::Play / Step::Split）的行為散在 is_blocked 重算、玩家輪替、
# 結束判定等好幾個地方，很難靠人工案例涵蓋。這裡改成把整場對局錄下來逐步重播。
#
# 這份測試「不判斷行為對不對」，只判斷「行為有沒有變」——這正是升級 Rails /
# 重構 Step 時需要的安全網。若行為是被刻意改變的，重新產生 fixture 即可，
# 但產生後的 diff 必須逐項確認。
#
#     docker compose -f docker-compose.dev.yml run --rm \
#       -e RAILS_ENV=test app bin/rails fixtures:game_transitions
RSpec.describe 'Game transitions (characterization)', type: :model do
  # 只有這兩種 step 是玩家動作；initialize_map_by_system 與 game_over 是系統產生的
  replayable = %w[place_stack split_stack].freeze

  # 以 fixture 錄下的盤面為起點，重建一個 Game
  def rebuild_game_at(players, step)
    room = Room.create!(name: "replay-#{SecureRandom.hex(4)}")
    game = Game.create!(room:, players:, current_player_index: step['current_player_index'])
    game.steps << GameStep.new(
      game:,
      step_number: step['step_number'],
      step_type: step['step_type'],
      current_player_index: step['current_player_index'],
      pastures: GameTransitionFixture.decode_pastures(step['pastures']),
      game_phase: step['game_phase']
    )
    game
  end

  def replay(game, action)
    case action['action_name']
    when 'place_stack'
      game.place_stack(
        target_x: action.dig('to_grid', 'x'),
        target_y: action.dig('to_grid', 'y')
      )
    when 'split_stack'
      game.split_stack(
        origin_x: action.dig('from_grid', 'x'),
        origin_y: action.dig('from_grid', 'y'),
        target_x: action.dig('to_grid', 'x'),
        target_y: action.dig('to_grid', 'y'),
        target_amount: action.dig('to_grid', 'stack', 'amount')
      )
    else
      raise "無法重播的 action: #{action['action_name'].inspect}"
    end
  end

  it 'fixture 有涵蓋 2 / 3 / 4 人的對局，且每場都下到結束' do
    games = GameTransitionFixture.games

    expect(games.map { |g| g['players_number'] }).to include(2, 3, 4)
    games.each do |g|
      expect(g['steps'].last['game_phase']).to eq('game_over'),
                                               "seed=#{g['seed']} 的對局沒有下到結束"
    end
  end

  GameTransitionFixture.games.each do |game_fixture|
    seed = game_fixture['seed']
    players = game_fixture['players']
    steps = game_fixture['steps']

    describe "對局 seed=#{seed}（#{game_fixture['players_number']} 人、#{steps.size} 步）" do
      steps.each_cons(2) do |before_step, after_step|
        next unless replayable.include?(after_step['step_type'])

        action = after_step['action']
        label = "step #{after_step['step_number']} #{action['action_name']} by #{action['author']}"

        it "重播 #{label} 得到相同結果" do
          game = rebuild_game_at(players, before_step)
          result = replay(game, action)

          expect(result.errors.full_messages).to be_empty

          produced = game.steps.order(:step_number).find { |s| s.step_number == after_step['step_number'] }
          expect(produced).to be_present, "沒有產生 step_number=#{after_step['step_number']}"

          expected_pastures = GameTransitionFixture.decode_pastures(after_step['pastures'])
          diff = GameTransitionFixture.diff_pastures(expected_pastures, produced.pastures)
          expect(diff).to be_empty, -> { "盤面與錄製結果不符：\n#{diff.join("\n")}" }

          expect(produced.game_phase).to eq(after_step['game_phase'])
          expect(produced.current_player_index).to eq(after_step['current_player_index'])
          expect(produced.action).to eq(action)
        end
      end
    end
  end
end
