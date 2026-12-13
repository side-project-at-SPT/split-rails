require 'rails_helper'

RSpec.describe RoomCountdown do
  include ActiveSupport::Testing::TimeHelpers

  subject(:countdown) { described_class.new(room.id) }

  let(:room) { Room.create!(name: 'countdown spec') }

  after { travel_back }

  it '沒開始倒數時是 0 秒' do
    expect(countdown.seconds).to eq(0)
  end

  it '剩餘秒數由開局時間算出，過了就是 0' do
    freeze_time
    countdown.start!(seconds: 5)
    expect(countdown.seconds).to eq(5)

    travel 1.5.seconds
    expect(countdown.seconds).to eq(4)

    travel 10.seconds
    expect(countdown.seconds).to eq(0)
  end

  it '打斷之後 cancel! 會清掉旗標與倒數' do
    countdown.start!(seconds: 5)
    countdown.interrupt!
    expect(countdown).to be_interrupted

    countdown.cancel!

    expect(countdown).not_to be_interrupted
    expect(countdown.seconds).to eq(0)
  end

  it '重新開始倒數會清掉上一次留下的打斷旗標' do
    countdown.interrupt!

    countdown.start!(seconds: 5)

    expect(countdown).not_to be_interrupted
  end

  it 'finished? 只在倒數真的走完時為真，被 cancel! 清掉的不算' do
    freeze_time
    countdown.start!(seconds: 5)
    expect(countdown).not_to be_finished

    travel 5.seconds
    expect(countdown).to be_finished

    countdown.cancel!
    expect(countdown).not_to be_finished
  end

  it '讀的是資料庫的最新值，不是 Room 物件上的舊值' do
    stale_room = Room.find(room.id)
    described_class.new(room.id).start!(seconds: 5)

    expect(stale_room.start_in_seconds).to be_positive
  end
end
