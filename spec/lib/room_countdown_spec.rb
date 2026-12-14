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

  # PR #32 review：開始、領走、取消都是帶條件的單一 UPDATE，同時發生時只有一方成功
  describe '同時發生時只有一方成功' do
    before { freeze_time }

    it 'start! 回傳開局時間；正在倒數時再 start! 回傳 nil，時間不變' do
      at = countdown.start!(seconds: 5)

      expect(at).to eq(5.seconds.from_now)
      expect(countdown.start!(seconds: 5)).to be_nil
      expect(countdown.starts_at).to eq(at)
    end

    it '上一輪的時間已經過了（沒被領走），可以開始新的一輪' do
      countdown.start!(seconds: 5)
      travel 6.seconds

      expect(countdown.start!(seconds: 5)).to eq(5.seconds.from_now)
    end

    it 'claim! 同一輪只領得到一次，領走後不再算在倒數中' do
      at = countdown.start!(seconds: 5)
      travel 5.seconds

      expect(countdown.claim!(at)).to be(true)
      expect(countdown.claim!(at)).to be(false)
      expect(countdown.starts_at).to be_nil
    end

    it '被打斷的、或不是這一輪的，claim! 領不到' do
      at = countdown.start!(seconds: 5)
      expect(countdown.claim!(at - 1.second)).to be(false)

      countdown.interrupt!
      expect(countdown.claim!(at)).to be(false)
    end

    it 'cancel!(at) 只清那一輪，已經換成新一輪就不動' do
      old = countdown.start!(seconds: 5)
      travel 6.seconds
      current = countdown.start!(seconds: 5)

      expect(countdown.cancel!(old)).to be(false)
      expect(countdown.starts_at).to eq(current)
      expect(countdown.cancel!(current)).to be(true)
    end
  end

  it '讀的是資料庫的最新值，不是 Room 物件上的舊值' do
    stale_room = Room.find(room.id)
    described_class.new(room.id).start!(seconds: 5)

    expect(stale_room.start_in_seconds).to be_positive
  end
end
