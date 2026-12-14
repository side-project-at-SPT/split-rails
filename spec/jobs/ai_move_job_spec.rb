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

  # PR #32 review：檢查和走棋原本沒有鎖，兩份相同的 job 同時跑時都會通過檢查、各走一步。
  # 要真的開兩條執行緒各用一條連線，所以這一組不包在測試的交易裡，跑完自己清掉建立的資料
  describe '兩份相同的 job 同時執行' do
    self.use_transactional_tests = false

    around do |example|
      started_at = Time.current
      begin
        example.run
      ensure
        # bots 和 visitors 互相參照，先拆掉一邊才刪得掉
        Visitor.where(created_at: started_at..).update_all(bot_id: nil)
        [GameStep, GameResult, Game, VisitorsRoom, Room, Bot, Visitor].each do |model|
          model.where(created_at: started_at..).delete_all
        end
      end
    end

    # 放置階段有「這個顏色已經放過」的規則擋著，重複的那一手會被規則拒絕，測不出鎖的作用；
    # 分割階段沒有這種擋法，所以在輪到 AI 分割時測
    it '只走一步，後一份拿到鎖時看到步數已經變了就跳過' do
      described_class.perform_now(game.id, ai_id, game.steps.count) # AI 放第一疊
      ai_grid = game.reload.pastures.find { |g| g['stack']['amount'].positive? }
      # 真人放在離 AI 最遠的空格，不要把 AI 那一疊圍死（圍死的話就輪不到 AI 分割）
      far = game.pastures.select { |g| g['stack']['amount'].zero? }
                .max_by { |g| ((g['x'] - ai_grid['x'])**2) + ((g['y'] - ai_grid['y'])**2) }
      game.place_stack(target_x: far['x'], target_y: far['y'])
      expect([game.reload.game_phase, game.current_player['id']]).to eq(['split_stack', ai_id])

      step_count = game.steps.count
      # 拉長「檢查完、還沒寫入」的空檔：沒有鎖的話，兩份 job 都會在這段時間裡通過檢查
      allow(Domain::SplitGame::Command::Split).to receive(:new).and_wrap_original do |original, **kwargs|
        sleep 0.3
        original.call(**kwargs)
      end

      threads = Array.new(2) do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            described_class.perform_now(game.id, ai_id, step_count)
          end
        end
      end
      threads.each(&:join)

      expect(game.reload.steps.count).to eq(step_count + 1)
    end
  end

  it '過時的 job（步數已經不同）直接跳過，同一手不會走兩次' do
    stale_step_count = game.steps.count
    described_class.perform_now(game.id, ai_id, stale_step_count)

    expect { described_class.perform_now(game.id, ai_id, stale_step_count) }
      .not_to(change { game.reload.steps.count })
  end
end
