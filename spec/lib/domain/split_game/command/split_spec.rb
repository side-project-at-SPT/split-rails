require 'rails_helper'

RSpec.describe Domain::SplitGame::Command::Split do
  let(:human) { Visitor.new_visitor }
  let(:bot) { Bot.create!(name: 'jev', owner: Visitor.new_visitor, webhook_url: '') } # 沒設定 webhook，不發請求
  let(:room) { Room.create!(name: 'split room', owner_id: human.id).tap { |r| r.players << human } }
  let(:ai_id) { bot.join_room(room) }

  # 走到「輪到 AI 分割」：挑 AI 先手的 seed，AI 先放，真人放在離 AI 最遠的空格（不要把 AI 那一疊圍死）
  let(:game) do
    ai_id
    game = (1..20).lazy.map { |seed| room.reload.start_new_game(seed:) }.find { |g| g.current_player['id'] == ai_id }
    Domain::SplitGame::Command::Play.new(game:, player: game.current_player).call
    ai_grid = game.reload.pastures.find { |g| g['stack']['amount'].positive? }
    far = game.pastures.select { |g| g['stack']['amount'].zero? }
              .max_by { |g| ((g['x'] - ai_grid['x'])**2) + ((g['y'] - ai_grid['y'])**2) }
    game.place_stack(target_x: far['x'], target_y: far['y'])
    game.reload
  end

  it 'AI 分割一次' do
    expect([game.game_phase, game.current_player['id']]).to eq(['split_stack', ai_id])

    expect { described_class.new(game:, player: game.current_player).call }.to change { game.steps.count }.by(1)
    expect(game.steps.last.step_type).to eq('split_stack')
  end

  # #23：原本被拒絕時只記 log 就回傳，沒有下一步，對局停在 AI 的回合
  it '規則拒絕這一手時拋錯，不默默停住' do
    rejected = Step::Split.new(
      game,
      original_grid: { 'x' => -1, 'y' => -1 },
      destination_grid: { 'x' => -1, 'y' => -2, 'stack' => { 'color' => game.current_player['color'], 'amount' => 1 } }
    ).exec
    allow(game).to receive(:split_stack).and_return(rejected)

    expect { described_class.new(game:, player: game.current_player).call }
      .to raise_error(Domain::SplitGame::Command::Errors::AiMoveRejectedError, /original pasture is not found/)
  end
end
