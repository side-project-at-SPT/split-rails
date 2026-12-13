require 'rails_helper'

RSpec.describe PlayerPresence do
  include ActiveSupport::Testing::TimeHelpers
  include GameStateHelpers

  let(:game) { create_game(players_number: 2).last }
  let(:player_id) { game.players.first['id'] }
  let(:other_id) { game.players.last['id'] }

  after { travel_back }

  it '加入、離開，並且只影響自己那一格' do
    described_class.join!(game_id: game.id, player_id:)

    expect(described_class.connected?(game_id: game.id, player_id:)).to be true
    expect(described_class.connected?(game_id: game.id, player_id: other_id)).to be false

    described_class.leave!(game_id: game.id, player_id:)

    expect(described_class.connected?(game_id: game.id, player_id:)).to be false
  end

  it '重複加入只留一筆，並刷新連線時間' do
    described_class.join!(game_id: game.id, player_id:)
    travel 50.minutes
    described_class.join!(game_id: game.id, player_id:)
    travel 50.minutes

    expect(described_class.where(game_id: game.id, player_id:).count).to eq(1)
    expect(described_class.connected?(game_id: game.id, player_id:)).to be true
  end

  it '超過 1 小時沒有重新連線就視為離線' do
    described_class.join!(game_id: game.id, player_id:)
    travel 61.minutes

    expect(described_class.connected?(game_id: game.id, player_id:)).to be false
  end
end
