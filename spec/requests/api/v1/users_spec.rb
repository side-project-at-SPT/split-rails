# frozen_string_literal: true

require 'swagger_helper'
version = 'v1'

RSpec.describe "#{version}/Users", type: :request do
  let(:user) { Visitor.new_visitor }
  let :Authorization do
    payload = { sub: user.id }
    token = Api::JsonWebToken.encode payload

    "Bearer #{token}"
  end

  path "/api/#{version}/users" do
    post '登入' do
      tags 'Users'
      # description ""
      consumes 'application/json'
      produces 'application/json'
      # NOTE: UsersController#create 直接從 body 最上層讀 name / password，
      #       沒有包在 user 之下。
      parameter name: :payload, in: :body, schema: {
        type: :object,
        properties: {
          name: { type: :string, example: 'player1' },
          password: { type: :string, example: 'password' }
        },
        required: %w[name password]
      }

      response 201, 'created.（帳號不存在時直接註冊）' do
        let(:payload) { { name: "player-#{SecureRandom.hex(4)}", password: 'password' } }

        run_test!
      end

      response 200, 'ok.（既有帳號登入）' do
        let(:existing_user) do
          Visitor.create!(name: "player-#{SecureRandom.hex(4)}", password: 'password', role: :user)
        end
        let(:payload) { { name: existing_user.name, password: 'password' } }

        run_test!
      end

      response 400, 'bad request.（新帳號密碼少於 6 碼）' do
        let(:payload) { { name: "player-#{SecureRandom.hex(4)}", password: 'short' } }

        run_test!
      end

      response 401, 'unauthorized.（密碼錯誤）' do
        let(:existing_user) do
          Visitor.create!(name: "player-#{SecureRandom.hex(4)}", password: 'password', role: :user)
        end
        let(:payload) { { name: existing_user.name, password: 'wrong-password' } }

        run_test!
      end
    end

    get '查詢線上使用者' do
      tags 'Users'
      # description ""
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response 200, 'ok.' do
        let(:offline_user) { Visitor.new_visitor }

        before do
          LobbyPresence.add(user)
          offline_user
        end

        run_test! do |response|
          online = JSON.parse(response.body)['users'].to_h { |u| [u['id'], u['is_online']] }
          expect(online).to include(user.id => true, offline_user.id => false)
        end
      end

      response 401, 'unauthorized.' do
        let(:Authorization) { nil }

        run_test!
      end
    end
  end

  path "/api/#{version}/me" do
    get '查詢個人資料' do
      tags 'Users'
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
