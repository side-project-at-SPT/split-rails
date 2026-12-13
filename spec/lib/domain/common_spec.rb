require 'rails_helper'

RSpec.describe Domain::Common do
  let(:pastures_1x5) do
    5.times.map do |i|
      HashWithIndifferentAccess.new(
        { x: 1, y: i, is_blocked: false, stack: { color: 'blank', amount: 0 } }
      )
    end
  end
  let(:colors) { %w[red blue] }
  let(:current_player_index) { 0 }

  describe '.recalculate_blocked!' do
    # 1x5 的直線地圖：(1,0)～(1,4)，每一格在地圖上的鄰居只有上下兩格
    def place(pastures, row, color, amount, is_blocked: false)
      pasture = pastures.find { |p| p[:y] == row }
      pasture[:stack] = { color:, amount: }.with_indifferent_access
      pasture[:is_blocked] = is_blocked
    end

    def blocked_at(pastures, row) = pastures.find { |p| p[:y] == row }[:is_blocked]

    let(:pastures) { pastures_1x5 }

    it 'blocks a stack with only one sheep' do
      place(pastures, 2, 'red', 1)
      described_class.recalculate_blocked!(around: pastures[2], pastures:)
      expect(blocked_at(pastures, 2)).to be true
    end

    it 'keeps a stack with more than one sheep and an empty neighbor unblocked' do
      place(pastures, 2, 'red', 5)
      place(pastures, 1, 'blue', 5)
      described_class.recalculate_blocked!(around: pastures[2], pastures:)
      expect(blocked_at(pastures, 2)).to be false
    end

    it 'blocks a stack whose neighbors on the map are all captured' do
      place(pastures, 2, 'red', 5)
      place(pastures, 1, 'blue', 5)
      place(pastures, 3, 'blue', 5)
      described_class.recalculate_blocked!(around: pastures[2], pastures:)
      expect(blocked_at(pastures, 2)).to be true
    end

    it 'never blocks a blank pasture' do
      place(pastures, 1, 'blue', 1)
      place(pastures, 3, 'blue', 1)
      described_class.recalculate_blocked!(around: pastures[2], pastures:)
      expect(blocked_at(pastures, 2)).to be false
    end

    it 'keeps an already blocked stack blocked' do
      place(pastures, 2, 'red', 5, is_blocked: true)
      described_class.recalculate_blocked!(around: pastures[2], pastures:)
      expect(blocked_at(pastures, 2)).to be true
    end

    it 'only updates the given pasture and its neighbors' do
      place(pastures, 4, 'red', 1)
      described_class.recalculate_blocked!(around: pastures[1], pastures:)
      expect(blocked_at(pastures, 4)).to be false
    end
  end

  describe '.slide_destinations' do
    def cell(col, row, amount = 0)
      { 'x' => col, 'y' => row, 'stack' => { 'color' => amount.zero? ? 'blank' : 'red', 'amount' => amount } }
    end

    it '每個方向滑到撞到東西或出界前的最後一格' do
      pastures = [cell(0, 0, 4), cell(1, 0), cell(2, 0), cell(3, 0, 2), cell(0, 1), cell(0, 2)]

      # [1, 0] 方向在 (3,0) 前停下；[0, 1] 方向滑到 (0,2) 出界前
      expect(described_class.slide_destinations(coord_x: 0, coord_y: 0, pastures:)).to contain_exactly([2, 0], [0, 2])
    end

    it '第一格就不是空地的方向不產生終點' do
      pastures = [cell(0, 0, 4), cell(1, 0, 3)]

      expect(described_class.slide_destinations(coord_x: 0, coord_y: 0, pastures:)).to be_empty
    end
  end

  describe '.next_available_player_index' do
    context 'when both players can play' do
      let(:pastures) do
        pastures_1x5.find { |pasture| pasture[:y] == 0 }.then do |pasture|
          pasture[:stack][:color] = 'red'
          pasture[:stack][:amount] = 16
        end
        pastures_1x5.find { |pasture| pasture[:y] == 4 }.then do |pasture|
          pasture[:stack][:color] = 'blue'
          pasture[:stack][:amount] = 16
        end
        pastures_1x5
      end

      it 'returns blue index(1)' do
        next_available_player_index = described_class.next_available_player_index(
          current_player_index:, colors:, pastures:
        )
        expect(next_available_player_index).to eq(1)
      end
    end

    context 'when red player can play' do
      let(:pastures) do
        pastures_1x5.find { |pasture| pasture[:y] == 3 }.then do |pasture|
          pasture[:stack][:color] = 'red'
          pasture[:stack][:amount] = 16
        end
        pastures_1x5.find { |pasture| pasture[:y] == 4 }.then do |pasture|
          pasture[:stack][:color] = 'blue'
          pasture[:stack][:amount] = 16
        end
        pastures_1x5
      end

      it 'returns red index(0)' do
        next_available_player_index = described_class.next_available_player_index(
          current_player_index: 1, colors:, pastures:
        )
        expect(next_available_player_index).to eq(0)
      end
    end

    context 'when blue player can play' do
      let(:pastures) do
        pastures_1x5.find { |pasture| pasture[:y] == 0 }.then do |pasture|
          pasture[:stack][:color] = 'red'
          pasture[:stack][:amount] = 16
        end
        pastures_1x5.find { |pasture| pasture[:y] == 1 }.then do |pasture|
          pasture[:stack][:color] = 'blue'
          pasture[:stack][:amount] = 16
        end
        pastures_1x5
      end

      it 'returns blue index(1)' do
        next_available_player_index = described_class.next_available_player_index(
          current_player_index: 0, colors:, pastures:
        )
        expect(next_available_player_index).to eq(1)
      end
    end
  end
end
