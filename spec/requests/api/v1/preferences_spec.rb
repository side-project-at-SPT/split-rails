# frozen_string_literal: true

require 'swagger_helper'
version = 'v1'

RSpec.describe "#{version}/Preferences", type: :request do
  let(:user) { Visitor.new_visitor }
  let :Authorization do
    payload = { sub: user.id }
    token = Api::JsonWebToken.encode payload

    "Bearer #{token}"
  end

  path "/api/#{version}/preferences" do
    patch '更新偏好設定' do
      tags 'Users/Preferences'
      # description ""
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      # NOTE: controller 讀的是 params.require(:preference)，但 Rails 的
      #       wrap_parameters 對 JSON 預設開啟，會把 body 自動包進 :preference，
      #       所以 client 直接送 { "nickname": "..." } 即可。
      parameter name: :payload, in: :body, schema: {
        type: :object,
        properties: {
          nickname: { type: :string, example: 'player1' }
        }
      }

      response 200, 'ok.' do
        let(:payload) { { nickname: 'new-nickname' } }

        run_test!
      end

      response 304, 'not modified.（送出與現值相同的設定）' do
        before { user.update!(preferences: { 'nickname' => 'same-nickname' }) }

        let(:payload) { { nickname: 'same-nickname' } }

        run_test!
      end

      response 401, 'unauthorized.' do
        let(:Authorization) { nil }
        let(:payload) { { nickname: 'new-nickname' } }

        run_test!
      end
    end

    get '查詢偏好設定' do
      tags 'Users/Preferences'
      # description ""
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response 200, 'ok.' do
        run_test!
      end

      response 401, 'unauthorized.' do
        let(:Authorization) { nil }

        run_test!
      end
    end
  end
end
