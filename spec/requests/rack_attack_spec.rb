require 'rails_helper'

RSpec.describe 'Rack::Attack' do
  # test 環境的 Rails.cache 是 null_store，計數不會累積；這裡換成真的 store
  around do |example|
    original = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rack::Attack.cache.store = original
  end

  it 'API 請求超過每 5 分鐘 100 次就回 429' do
    100.times { get '/api/v1/me' }
    expect(response).to have_http_status(:unauthorized)

    get '/api/v1/me'
    expect(response).to have_http_status(:too_many_requests)
  end

  it '健康檢查 /up 不受限流' do
    101.times { get '/up' }

    expect(response).to have_http_status(:ok)
  end

  it '同一個 IP 1 分鐘內登入超過 10 次就被封鎖' do
    10.times { post '/api/v1/users/login-as-visitor' }
    expect(response).not_to have_http_status(:forbidden)

    post '/api/v1/users/login-as-visitor'
    expect(response).to have_http_status(:forbidden)
  end
end
