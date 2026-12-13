require 'rails_helper'

# RoomChannel 負責開局前的所有互動：加入房間、選角色、準備、踢人。
RSpec.describe RoomChannel, type: :channel do
  let(:owner) { Visitor.new_visitor }
  let(:guest) { Visitor.new_visitor }
  let(:room) { Room.create!(name: 'spec room', owner_id: owner.id) }
  let(:token) { owner.knock_knock(room) }

  describe '#subscribed' do
    it 'token 有效時加入房間並訂閱' do
      stub_connection current_user: owner

      expect { subscribe(room_id: room.id, token:) }
        .to change { room.players.reload.count }.by(1)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_for(room)
    end

    it 'token 無效時拒絕訂閱' do
      stub_connection current_user: owner
      subscribe(room_id: room.id, token: 'not-a-jwt')

      expect(subscription).to be_rejected
    end

    # 注意：這代表斷線重連時無法重新訂閱同一個房間。
    it '已經在房間裡的人再次訂閱會被拒絕' do
      room.players << owner
      stub_connection current_user: owner
      subscribe(room_id: room.id, token:)

      expect(subscription).to be_rejected
    end

    it '房間不存在時拒絕訂閱' do
      stub_connection current_user: owner
      subscribe(room_id: -1, token:)

      expect(subscription).to be_rejected
    end
  end

  describe '房間內的操作' do
    before do
      stub_connection current_user: owner
      subscribe(room_id: room.id, token:)
    end

    describe '#set_character' do
      it '更新自己的角色' do
        perform :set_character, { 'character' => 'papua' }

        expect(owner.reload.character).to eq('papua')
      end
    end

    describe '#ready / #cancel_ready' do
      it '切換自己的準備狀態' do
        perform :ready
        expect(owner.reload).to be_ready

        perform :cancel_ready
        expect(owner.reload).not_to be_ready
      end

      # 只有一位玩家準備好時 Room#ready_to_start? 會回 false
      # （需要至少兩人且全部準備），因此不會進入倒數迴圈。
      it '人數不足時不會開始倒數' do
        perform :ready

        expect(room.reload.status).to eq('waiting')
        expect(room.start_in_seconds).to be_zero
      end
    end

    describe '#kick_player' do
      before { room.players << guest }

      it '房主可以把其他玩家踢出房間' do
        expect { perform :kick_player, { 'player_id' => guest.id } }
          .to change { room.players.reload.count }.by(-1)

        expect(room.players.reload).not_to include(guest)
      end

      it '對不存在的玩家不做任何事' do
        expect { perform :kick_player, { 'player_id' => -1 } }
          .not_to(change { room.players.reload.count })
      end
    end
  end

  # 全員準備後的開局倒數（Phase 5b R-2 換後端前補的特性測試）。
  # sleep 換成「時間快轉一秒」，倒數不論是靠遞減還是靠時間差算都適用。
  # Phase 7 S-4a 起倒數在 GameStartCountdownJob 裡跑，所以用 perform_enqueued_jobs 把 job 實際執行
  describe '開局倒數' do
    include ActiveSupport::Testing::TimeHelpers
    include ActiveJob::TestHelper

    let(:events) do
      broadcasts(RoomChannel.broadcasting_for(room)).map { |m| JSON.parse(m) }
    end

    before do
      # travel 會把時間捨去到整秒；先凍結，每次快轉才會剛好一秒
      freeze_time
      stub_connection current_user: owner
      subscribe(room_id: room.id, token:)
      room.players << guest
      guest.ready!
    end

    after { travel_back }

    it '全員準備後每秒廣播剩餘秒數，數完就開局' do
      allow_any_instance_of(Room).to receive(:sleep) { travel(1.second) }

      expect { perform_enqueued_jobs { perform :ready } }.to change { room.games.count }.by(1)

      expect(events.select { |e| e['event'] == 'game_start_in_seconds' }.map { |e| e['seconds'] })
        .to eq([5, 4, 3, 2, 1])
      expect(events.last).to include('event' => 'game_started', 'game_id' => room.games.last.id)
      expect(room.start_in_seconds).to be_zero
    end

    it '倒數中途有人取消準備，就不開局' do
      ticks = 0
      allow_any_instance_of(Room).to receive(:sleep) do
        travel(1.second)
        ticks += 1
        RoomCountdown.new(room.id).interrupt! if ticks == 2
      end

      expect { perform_enqueued_jobs { perform :ready } }.not_to(change { room.games.count })

      expect(events.map { |e| e['event'] }).to include('starting_game_is_cancelled')
      expect(events.map { |e| e['event'] }).not_to include('game_started')
      expect(room.start_in_seconds).to be_zero
      expect(RoomCountdown.new(room.id)).not_to be_interrupted
    end

    it 'ready 本身不再等倒數：只排一個 job 就回來' do
      expect { perform :ready }.to have_enqueued_job(GameStartCountdownJob).with(room.id)

      expect(room.games.count).to eq(0)
      expect(room.reload.status).to eq('starting')
    end

    it '倒數被別人清掉（例如有人加入房間）就不開局' do
      ticks = 0
      allow_any_instance_of(Room).to receive(:sleep) do
        travel(1.second)
        ticks += 1
        RoomCountdown.new(room.id).cancel! if ticks == 2
      end

      expect { perform_enqueued_jobs { perform :ready } }.not_to(change { room.games.count })
      expect(events.map { |e| e['event'] }).not_to include('game_started')
    end
  end

  describe '#kick_player（非房主）' do
    it '不能踢人' do
      room.players << owner
      stub_connection current_user: guest
      subscribe(room_id: room.id, token: guest.knock_knock(room))

      expect { perform :kick_player, { 'player_id' => owner.id } }
        .not_to(change { room.players.reload.count })
    end
  end

  describe '#unsubscribed' do
    it '離開房間' do
      stub_connection current_user: owner
      subscribe(room_id: room.id, token:)

      expect { unsubscribe }.to change { room.players.reload.count }.by(-1)
    end
  end
end
