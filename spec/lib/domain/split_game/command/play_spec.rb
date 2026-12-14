require 'rails_helper'

RSpec.describe Domain::SplitGame::Command::Play do
  let(:room) { Room.create(name: 'room') }
  let(:user) { Visitor.new_visitor }
  let(:bot) { Bot.create(owner: user, name: 'bot', webhook_url: 'https://localhost:3000/mybot/c8763') }
  let(:bot_player) { Visitor.find(bot.join_room(room)) }
  let(:another_player) { Visitor.new_visitor(role: :test_dummy) }
  let(:game) do
    bot_player.touch
    room.players << another_player
    room.save
    room.start_new_game(seed: 0)
  end

  before do
    mock_http = double('HTTPX')
    mock_response = double('Response')

    allow(HTTPX).to receive(:with).and_return(mock_http)
    allow(mock_http).to receive(:with).and_return(mock_http)
    allow(mock_http).to receive(:get).and_return(mock_response)
    allow(mock_response).to receive(:raise_for_status)
    allow(mock_response).to receive(:json).and_return({ 'ip' => '8.8.8.8', 'city' => 'Mountain View' })
  end

  it 'places a stack' do
    expect do
      described_class.new(game:, player: bot_player).call
    end.not_to raise_error

    expect(game.steps.last.step_type).to eq('place_stack')
  end

  # #23：webhook 的回傳值還沒用上，找不到 bot 也照樣放
  it 'AI 玩家沒有對應的 bot 時照樣放' do
    bot_player.update!(bot: nil)

    expect { described_class.new(game:, player: bot_player).call }.to change { game.steps.count }.by(1)
  end

  # #23：原本被拒絕時只記 log 就回傳，沒有下一步，對局停在 AI 的回合
  it '規則拒絕這一手時拋錯，不默默停住' do
    rejected = Step::Play.new(
      game, destination_grid: { 'x' => -1, 'y' => -1, 'stack' => { 'color' => game.current_player['color'] } }
    ).exec
    allow(game).to receive(:place_stack).and_return(rejected)

    expect { described_class.new(game:, player: bot_player).call }
      .to raise_error(Domain::SplitGame::Command::Errors::AiMoveRejectedError, /Pasture is not found/)
  end
end
