require 'rails_helper'

RSpec.describe Api::JsonWebToken do
  it '自己簽發的 token 解得開' do
    token = described_class.encode({ sub: 42 })

    expect(described_class.decode(token)[:sub]).to eq(42)
  end

  # GaaS 整合移除後（2026-12-13），其他 issuer 的 token 一律不認，也不會再對外連線驗證
  it '其他 issuer 的 token 回傳 nil' do
    token = JWT.encode({ sub: 42, iss: 'https://dev-1l0ixjw8yohsluoi.us.auth0.com/' }, 'whatever')

    expect(described_class.decode(token)).to be_nil
  end

  it '簽章不對就拋 JWT::VerificationError' do
    token = JWT.encode({ sub: 42, iss: described_class::BASE_ISSUER }, 'wrong-secret')

    expect { described_class.decode(token) }.to raise_error(JWT::VerificationError)
  end
end
