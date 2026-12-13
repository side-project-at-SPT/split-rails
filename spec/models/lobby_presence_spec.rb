require 'rails_helper'

RSpec.describe LobbyPresence do
  let(:visitor) { Visitor.new_visitor }

  it '加入與移除線上名單' do
    described_class.add(visitor)
    expect(described_class.online?(visitor.id)).to be true

    described_class.remove(visitor)

    expect(described_class.online?(visitor.id)).to be false
  end

  it '重複加入只留一筆' do
    2.times { described_class.add(visitor) }

    expect(described_class.where(visitor:).count).to eq(1)
  end
end
