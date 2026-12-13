require 'rails_helper'

# AI 的每一手是一個 job（Phase 7 S-4b）
RSpec.describe AiMoveJob do
  include ActiveJob::TestHelper

  let(:human) { Visitor.new_visitor }
  let(:bot) do
    Bot.create!(name: 'jev', owner: Visitor.new_visitor, webhook_url: 'https://jev.example.com/decide').tap(&:online!)
  end
  let(:room) { Room.create!(name: 'ai job room') }
  let(:ai_id) { bot.join_room(room) }

  # 兩人局的先手一定是 room.players 的第一位（不隨 seed 變，B-3/B-4 待處理）；
  # room.players 沒指定排序，實際上依 visitor id，所以先建 AI 再建真人，讓 AI 先手
  let(:game) do
    ai_id
    room.players << human
    room.update!(owner_id: human.id)
    room.reload.start_new_game(seed: 1).tap { |g| raise 'AI 應該先手' unless g.current_player['id'] == ai_id }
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
