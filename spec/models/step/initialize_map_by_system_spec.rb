require 'rails_helper'

# 地圖產生策略由環境變數 MAP_GENERATE_STRATEGY 決定（Phase 5b R-2，原本是 Redis 旗標）
RSpec.describe Step::InitializeMapBySystem do
  include GameStateHelpers

  def stub_strategy(value)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('MAP_GENERATE_STRATEGY', anything).and_return(value)
  end

  it '沒設環境變數時用隨機放格子' do
    expect_any_instance_of(described_class).to receive(:generate_map_by_randomly_place_grid).and_call_original

    create_game(players_number: 2)
  end

  it "設成 '1' 時改用從方格挖洞" do
    stub_strategy('1')
    expect_any_instance_of(described_class).to receive(:generate_map_by_drop_grid_of_square_grids).and_call_original

    expect(create_game(players_number: 2).last.pastures).not_to be_empty
  end

  it '不認得的值直接報錯' do
    stub_strategy('9')

    expect { create_game(players_number: 2) }.to raise_error(RuntimeError, 'Invalid counter')
  end
end
