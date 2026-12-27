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

  describe '對局進行中訂閱房間' do
    let(:spectator) { Visitor.new_visitor }
    let(:game) { room.start_new_game(seed: 12) }

    before do
      room.players << [owner, guest]
      game
      stub_connection current_user: spectator
    end

    it '旁觀者能收到房間訊息，進出時不變更名單也不廣播玩家進出' do
      subscribe(room_id: room.id, token: spectator.knock_knock(room))

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_for(room)
      expect(room.players.reload).to contain_exactly(owner, guest)
      unsubscribe
      expect(broadcasts(RoomChannel.broadcasting_for(room))).to be_empty
      expect(broadcasts('lobby_channel')).to be_empty
    end

    it '旁觀者不能結束對局、準備或發送房間廣播' do
      subscribe(room_id: room.id, token: spectator.knock_knock(room))

      perform :close_game
      perform :ready
      perform :receive, { event: 'room_updated' }

      expect(game.reload).to be_on_going
      expect(spectator.reload).not_to be_ready
      expect(broadcasts(RoomChannel.broadcasting_for(room))).to be_empty
    end

    context '開局時的玩家斷線後重連' do
      before do
        room.players.delete(guest)
        stub_connection current_user: guest
        subscribe(room_id: room.id, token: guest.knock_knock(room))
      end

      it '能重新加入並結束對局' do
        expect(room.players.reload).to include(guest)
        perform :close_game
        expect(game.reload).to be_finished
      end

      it '被移出房間後不能再結束對局' do
        room.players.delete(guest)
        perform :close_game
        expect(game.reload).to be_on_going
      end
    end

    it '對局結束後新訂閱的人可以加入房間' do
      game.close
      subscribe(room_id: room.id, token: spectator.knock_knock(room))

      expect(room.players.reload).to include(spectator)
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

      # 只有一位玩家準備好時 Room#start_countdown_if_ready 會回 nil
      # （需要至少兩人且全部準備），因此不會開始倒數。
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
  # Phase 7 S-4a 起倒數在 GameStartCountdownJob 裡跑；PR #32 review 後改成一秒一個 job、不 sleep，
  # 所以測試照 job 排定的時間快轉並逐一執行
  describe '開局倒數' do
    include ActiveSupport::Testing::TimeHelpers
    include ActiveJob::TestHelper

    let(:events) do
      broadcasts(RoomChannel.broadcasting_for(room)).map { |m| JSON.parse(m) }
    end
    let(:event_names) { events.map { |e| e['event'] } }

    # 倒數是一秒一個 GameStartCountdownJob。照排定的時間一個一個執行：
    # 時間快轉到 job 排定的那一刻再執行，執行前先 yield 第幾個 job，讓測試在中途插手
    def run_countdown(max_jobs: 20)
      max_jobs.times do |i|
        break unless (job = take_countdown_job)

        travel_to(Time.zone.at(job[:at])) if job[:at] && job[:at] > Time.current.to_f
        yield i if block_given?
        GameStartCountdownJob.perform_now(*ActiveJob::Arguments.deserialize(job[:args]))
      end
    end

    def take_countdown_job
      job = queue_adapter.enqueued_jobs.find { |j| j[:job] == GameStartCountdownJob }
      queue_adapter.enqueued_jobs.delete(job) if job
    end

    before do
      # travel 會把時間捨去到整秒；先凍結，開局時間才會剛好落在整秒
      freeze_time
      stub_connection current_user: owner
      subscribe(room_id: room.id, token:)
      room.players << guest
      guest.ready!
    end

    after { travel_back }

    it '全員準備後每秒廣播剩餘秒數，數完就開局' do
      expect do
        perform :ready
        run_countdown
      end.to change { room.games.count }.by(1)

      expect(events.select { |e| e['event'] == 'game_start_in_seconds' }.map { |e| e['seconds'] })
        .to eq([5, 4, 3, 2, 1])
      expect(events.last).to include('event' => 'game_started', 'game_id' => room.games.last.id)
      expect(room.start_in_seconds).to be_zero
    end

    it 'ready 只排一個 job 就回來；每個 job 不等待，只排下一秒的 job' do
      expect { perform :ready }.to have_enqueued_job(GameStartCountdownJob).with(room.id, 5.seconds.from_now)
      expect(room.games.count).to eq(0)
      expect(room.reload.status).to eq('starting')

      job = GameStartCountdownJob.new(*ActiveJob::Arguments.deserialize(queue_adapter.enqueued_jobs.last[:args]))
      allow(job).to receive(:sleep)

      expect { job.perform_now }.to have_enqueued_job(GameStartCountdownJob).at(1.second.from_now)
      expect(job).not_to have_received(:sleep)
    end

    it '倒數中途有人取消準備，就不開局' do
      expect do
        perform :ready
        run_countdown { |i| RoomCountdown.new(room.id).interrupt! if i == 2 }
      end.not_to(change { room.games.count })

      # 下一秒的 job 就取消，不會數到底才發現
      expect(events.select { |e| e['event'] == 'game_start_in_seconds' }.map { |e| e['seconds'] }).to eq([5, 4])
      expect(event_names).to include('starting_game_is_cancelled')
      expect(event_names).not_to include('game_started')
      expect(room.start_in_seconds).to be_zero
      expect(RoomCountdown.new(room.id)).not_to be_interrupted
    end

    it '倒數被別人清掉就不開局' do
      expect do
        perform :ready
        run_countdown { |i| RoomCountdown.new(room.id).cancel! if i == 2 }
      end.not_to(change { room.games.count })
      expect(event_names).not_to include('game_started')
    end

    it '時間到時不是全員準備（倒數中有人加入）就取消，不開局' do
      newcomer = Visitor.new_visitor
      expect do
        perform :ready
        run_countdown { |i| room.players << newcomer if i == 3 }
      end.not_to(change { room.games.count })

      expect(event_names).to include('starting_game_is_cancelled')
    end

    it 'job 晚到（開局時間已過）時也會先看有沒有人取消，不會直接開局' do
      perform :ready
      RoomCountdown.new(room.id).interrupt!
      travel 6.seconds

      expect { run_countdown }.not_to(change { room.games.count })
      expect(event_names).to include('starting_game_is_cancelled')
    end

    it 'job 晚太久才執行到（超過 LATE_LIMIT）就取消，不在沒預期的時候開局' do
      perform :ready
      travel 5.seconds + GameStartCountdownJob::LATE_LIMIT + 1.second

      expect { run_countdown }.not_to(change { room.games.count })
      expect(event_names).to include('starting_game_is_cancelled')
    end

    it '同一輪倒數的 job 重複或重跑，只會開一局' do
      perform :ready
      starts_at = RoomCountdown.new(room.id).starts_at
      GameStartCountdownJob.perform_later(room.id, starts_at) # 重複的一份
      # 兩份 job 同時跑時，「沒有進行中的對局」的檢查兩份都會通過；這裡讓它一律通過來模擬，
      # 只剩「領走這一輪」擋得住第二局
      allow_any_instance_of(Room).to receive(:everyone_ready?).and_return(true)

      expect { run_countdown(max_jobs: 40) }.to change { room.games.count }.by(1)
      expect { GameStartCountdownJob.perform_now(room.id, starts_at) }.not_to(change { room.games.count })
      expect(event_names.count('game_started')).to eq(1)
    end

    it '倒數中再按一次準備，不會開始第二輪' do
      perform :ready

      expect { perform :ready }.not_to have_enqueued_job(GameStartCountdownJob)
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
