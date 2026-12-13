require 'rails_helper'

# Phase 5b R-1：把 $redis 包成各用途的類別。
# key 名稱刻意鎖住——部署當下 Redis 裡還有舊資料，改名就會讀不到。
RSpec.describe 'KeyValueStore 的各用途封裝' do
  let(:redis) { KeyValueStore.redis }
  let(:id) { SecureRandom.random_number(10**9) + 10**9 }
  let(:other_id) { id + 1 }

  after { redis.del(redis.keys("*#{id}*")) if redis.keys("*#{id}*").any? }

  describe RoomCountdown do
    subject(:countdown) { described_class.new(id) }

    it '倒數：開始、每次減一、讀秒' do
      expect(countdown.seconds).to eq(0)

      countdown.start!(seconds: 5)
      countdown.tick!

      expect(countdown.seconds).to eq(4)
      expect(redis.get("room_#{id}:game_start_in_seconds")).to eq('4')
    end

    it '打斷之後 cancel! 會清掉旗標與倒數' do
      countdown.start!(seconds: 5)
      countdown.interrupt!
      expect(countdown).to be_interrupted
      expect(redis.get("room_#{id}:start_game_interrupted")).to be_present

      countdown.cancel!

      expect(countdown).not_to be_interrupted
      expect(countdown.seconds).to eq(0)
    end
  end

  describe PlayerPresence do
    subject(:presence) { described_class.new(game_id: id, player_id: 7) }

    it '加入、離開，並且只影響自己那一格' do
      presence.join!
      expect(presence).to be_connected
      expect(described_class.new(game_id: id, player_id: 8)).not_to be_connected
      expect(redis.ttl("game_#{id}:7:connected")).to be_between(1, 1.hour.to_i)

      presence.leave!

      expect(presence).not_to be_connected
    end
  end

  describe LobbyPresence do
    let(:user) { Visitor.new(id:, name: 'lobby-spec') }

    after { redis.hdel(LobbyPresence::KEY, id) }

    it '加入與移除線上名單' do
      described_class.add(user)
      expect(described_class.online?(id)).to be true
      expect(redis.hget('lobby_channel_users', id)).to eq('lobby-spec')

      described_class.remove(user)

      expect(described_class.online?(id)).to be false
    end
  end

  describe GaasSession do
    it '房間對應有 1 小時期限' do
      described_class.link_room(id, 'gaas-room-1')

      expect(described_class.gaas_room_id(id)).to eq('gaas-room-1')
      expect(redis.ttl("gaas_room_id_of:#{id}")).to be_between(1, 1.hour.to_i)
    end

    it '收集房間的 token，clear_room 一併清掉對應與 token' do
      described_class.link_room(id, 'gaas-room-1')
      described_class.remember_user_token(id, 'token-a')
      described_class.add_room_token(id, described_class.user_token(id))
      described_class.add_room_token(id, 'token-b')

      expect(described_class.room_tokens(id)).to eq(%w[token-a token-b])
      expect(redis.get("user:#{id}:gaas_auth0_token")).to eq('token-a')
      expect(redis.lrange("room:#{id}:gaas_tokens", 0, -1)).to eq(%w[token-a token-b])

      described_class.clear_room(id)

      expect(described_class.gaas_room_id(id)).to be_nil
      expect(described_class.room_tokens(id)).to be_empty
    end

    it '只會清掉指定房間' do
      described_class.link_room(other_id, 'gaas-room-2')
      described_class.clear_room(id)

      expect(described_class.gaas_room_id(other_id)).to eq('gaas-room-2')
    ensure
      described_class.clear_room(other_id)
    end
  end

  describe MapGenerateStrategyFlag do
    it '沒設時是 nil，設了就讀得到' do
      original = redis.get(described_class::KEY)
      redis.del(described_class::KEY)
      expect(described_class.value).to be_nil

      redis.set('flag_map_generate_strategy', '1')
      expect(described_class.value).to eq('1')
    ensure
      original ? redis.set(described_class::KEY, original) : redis.del(described_class::KEY)
    end
  end
end
