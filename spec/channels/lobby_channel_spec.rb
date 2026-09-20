require 'rails_helper'

RSpec.describe LobbyChannel, type: :channel do
  let(:user) { Visitor.new_visitor }

  before { stub_connection current_user: user }

  describe '#subscribed' do
    it '訂閱大廳並把自己登記為線上' do
      subscribe

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_from('lobby_channel')
      expect($redis.hexists('lobby_channel_users', user.id)).to be true
    end
  end

  describe '#unsubscribed' do
    it '從線上名單中移除自己' do
      subscribe
      unsubscribe

      expect($redis.hexists('lobby_channel_users', user.id)).to be false
    end
  end

  describe '#echo' do
    it '把訊息廣播到大廳' do
      subscribe

      expect { perform :echo, { 'message' => 'hello' } }
        .to have_broadcasted_to('lobby_channel')
        .with(hash_including(event: 'echo', user_id: user.id))
    end
  end
end
