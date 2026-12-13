require 'rails_helper'

# B-2 的驗收：外部決策服務（jev）從註冊到被派進房間的完整流程，
# 全程只用公開 API，不走 rails console 之類的後門。
#
# 修好之前這條路是斷的——RoomsController#bots 只挑 status 為 online 的 bot，
# 但沒有任何 production 程式碼能把 bot 設成 online（BotsController 的
# permit 清單漏了 :status），所以永遠回 "No AI player available"。
RSpec.describe 'Bot onboarding', type: :request do
  let(:owner) { Visitor.new_visitor }
  let(:headers) do
    { 'Authorization' => "Bearer #{Api::JsonWebToken.encode({ sub: owner.id })}" }
  end

  def json = JSON.parse(response.body)

  it '註冊 bot → 宣告上線 → 被派進房間' do
    # 1. 註冊
    post '/api/v1/bots',
         params: { bot: { name: 'jev', webhook_url: 'https://jev.example.com/decide' } },
         headers:, as: :json
    expect(response).to have_http_status(:created)

    bot_id = json['id']
    expect(json['status']).to eq('offline'), '新註冊的 bot 預設為離線'

    # 2. 宣告上線（jev 服務啟動時做這件事）
    patch "/api/v1/bots/#{bot_id}", params: { bot: { status: 'online' } }, headers:, as: :json
    expect(response).to have_http_status(:ok)
    expect(Bot.find(bot_id)).to be_online

    # 3. 開一間房並加入
    post '/api/v1/rooms', params: { name: 'a room' }, headers:, as: :json
    expect(response).to have_http_status(:created)
    room = Room.find(json['room']['id'])
    room.players << owner

    # 4. 把 AI 派進房間
    post "/api/v1/rooms/#{room.id}/bots", headers:, as: :json
    expect(response).to have_http_status(:ok)
    expect(json).to have_key('ai_player_id')

    ai_player = Visitor.find(json['ai_player_id'])
    expect(ai_player.role).to eq('ai')
    expect(ai_player.bot.webhook_url).to eq('https://jev.example.com/decide')
    expect(room.players.reload).to include(ai_player)
  end

  it '沒有任何 bot 上線時回報無可用 AI' do
    Bot.create!(name: 'offline-bot', owner:, webhook_url: 'https://jev.example.com/decide')

    post '/api/v1/rooms', params: { name: 'a room' }, headers:, as: :json
    room = Room.find(json['room']['id'])
    room.players << owner

    post "/api/v1/rooms/#{room.id}/bots", headers:, as: :json

    expect(json['message']).to eq('No AI player available')
    expect(json).not_to have_key('ai_player_id')
  end

  it '宣告離線後就不會再被派進房間' do
    bot = Bot.create!(name: 'jev', owner:, webhook_url: 'https://jev.example.com/decide')
    bot.online!

    patch "/api/v1/bots/#{bot.id}", params: { bot: { status: 'offline' } }, headers:, as: :json
    expect(bot.reload).to be_offline

    post '/api/v1/rooms', params: { name: 'a room' }, headers:, as: :json
    room = Room.find(json['room']['id'])
    room.players << owner

    post "/api/v1/rooms/#{room.id}/bots", headers:, as: :json

    expect(json['message']).to eq('No AI player available')
  end
end
