require 'rails_helper'

# Phase 1a 的驗收：一局「真人 + AI」的對局能否從頭跑到結束。
#
# 這條路同時踩到三個修好的 bug：
#   B-2  沒有 bot 能上線 -> AI 根本加不進房間
#   B-8  合法動作清單混進不可執行的動作 -> AI 抽中就卡住
#   B-10 換下一位玩家時對真人拋 NotAiPlayerError
RSpec.describe 'AI game', type: :request do
  # AI 的每一手是一個 AiMoveJob（Phase 7 S-4b）；perform_enqueued_jobs 讓排進來的 job 立刻執行
  include ActiveJob::TestHelper

  let(:human) { Visitor.new_visitor }
  let(:bot_owner) { Visitor.new_visitor }
  let(:bot) do
    Bot.create!(name: 'jev', owner: bot_owner, webhook_url: 'https://jev.example.com/decide').tap(&:online!)
  end

  before do
    # Bot#generate_grid_to_place_stack 會對 webhook 發出 HTTP 請求。
    # 目前它的回傳值並未被採用（Phase 8 才會接上），這裡只要讓它不要真的連線。
    allow(HTTPX).to receive(:with).and_return(
      instance_double(HTTPX::Session).tap do |session|
        allow(session).to receive(:with).and_return(session)
        allow(session).to receive(:get).and_return(
          instance_double(HTTPX::Response, raise_for_status: nil, json: {})
        )
      end
    )
  end

  around { |example| perform_enqueued_jobs { example.run } }

  it '真人 + AI 的對局可以下到結束' do
    room = Room.create!(name: 'ai room', owner_id: human.id)
    room.players << human
    bot.join_room(room)

    expect(room.players.reload.map(&:role)).to include('ai')

    game = room.start_new_game(seed: 1)

    # 開局由「第一位玩家」起手。若是 AI，這一步會把 AI 的回合連鎖跑掉。
    expect { Domain::SplitGame::Command::Move.trigger_next_player(game:) }.not_to raise_error

    # 接著由真人推進，AI 的回合由引擎自動接手
    200.times do
      game.reload
      break if game.finished? || game.game_phase.in?(%w[game_over game_interrupted])

      # 只在輪到真人時出手
      next unless game.current_player['id'] == human.id

      case game.game_phase
      when 'place_stack'
        grid = game.pastures.find { |g| g['stack']['amount'].zero? }
        result = game.place_stack(target_x: grid['x'], target_y: grid['y'])
      when 'split_stack'
        action = Domain::SplitGame::Query::ShowAvailableSplitAction.new(game:).call.first
        break if action.nil?

        origin, tx, ty = action
        result = game.split_stack(
          origin_x: origin['x'], origin_y: origin['y'],
          target_x: tx, target_y: ty, target_amount: 1
        )
      end

      expect(result.errors.full_messages).to be_empty

      Domain::SplitGame::Command::Move.trigger_next_player(game: game.reload)
    end

    expect(game.reload.game_phase).to eq('game_over')
    expect(game.pastures.count { |g| g['stack']['color'] != 'blank' }).to be_positive
  end
end
