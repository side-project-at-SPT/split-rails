require 'rails_helper'

# AI 的每一手是一個 job（Phase 7 S-4b）
RSpec.describe AiMoveJob do
  include ActiveJob::TestHelper

  let(:human) { Visitor.new_visitor }
  let(:bot) do
    Bot.create!(name: 'jev', owner: Visitor.new_visitor, webhook_url: 'https://jev.example.com/decide').tap(&:online!)
  end
  let(:room) { Room.create!(name: 'ai job room', owner_id: human.id).tap { |r| r.players << human } }
  let(:ai_id) { bot.join_room(room) }

  # 先手依 seed 決定；挑一個 AI 先手的 seed
  let(:game) do
    ai_id
    (1..20).lazy.map { |seed| room.reload.start_new_game(seed:) }.find { |g| g.current_player['id'] == ai_id }
  end

  before do
    # Bot 會對 webhook 發 HTTP（回傳值目前沒用到），不要真的連線
    allow(HTTPX).to receive(:with).and_return(
      instance_double(HTTPX::Session).tap do |session|
        allow(session).to receive(:with).and_return(session)
        allow(session).to receive(:get).and_return(instance_double(HTTPX::Response, json: {}))
      end
    )
  end

  it '輪到 AI 時排一個 job，不在呼叫端同步走棋' do
    step_count = game.steps.count

    expect { Domain::SplitGame::Command::Move.trigger_next_player(game:) }
      .to have_enqueued_job(described_class).with(game.id, ai_id, step_count)

    expect(game.reload.steps.count).to eq(step_count)
  end

  it '輪到真人時不排 job' do
    described_class.perform_now(game.id, ai_id, game.steps.count) # AI 走完，輪到真人
    expect(game.reload.current_player['id']).to eq(human.id)

    expect { Domain::SplitGame::Command::Move.trigger_next_player(game:) }.not_to have_enqueued_job(described_class)
  end

  it '執行時 AI 走一步，接著輪到真人' do
    expect { described_class.perform_now(game.id, ai_id, game.steps.count) }
      .to change { game.reload.steps.count }.by(1)

    expect(game.current_player['id']).to eq(human.id)
  end

  it '過時的 job（步數已經不同）直接跳過，同一手不會走兩次' do
    stale_step_count = game.steps.count
    described_class.perform_now(game.id, ai_id, stale_step_count)

    expect { described_class.perform_now(game.id, ai_id, stale_step_count) }
      .not_to(change { game.reload.steps.count })
  end
end
