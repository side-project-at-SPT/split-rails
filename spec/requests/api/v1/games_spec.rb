# frozen_string_literal: true

require 'swagger_helper'
version = 'v1'

RSpec.describe "#{version}/Games", type: :request do
  let(:user) { Visitor.new_visitor }
  let :Authorization do
    payload = { sub: user.id }
    token = Api::JsonWebToken.encode payload

    "Bearer #{token}"
  end

  let(:game) do
    room = Room.create!(name: 'spec room')
    room.players << user
    room.players << Visitor.new_visitor
    room.start_new_game(seed: 1)
  end

  path "/api/#{version}/games/{id}" do
    get '查詢遊戲狀態' do
      tags 'Games'
      # description ""
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :id, in: :path, type: :string
      parameter name: :step, in: :query, type: :integer, required: false,
                description: '省略時回傳最新的一步'

      response 200, 'ok.' do
        let(:id) { game.id }
        let(:step) { nil }

        run_test!
      end

      response 404, 'not found.' do
        let(:id) { -1 }
        let(:step) { nil }

        run_test!
      end
    end
  end
end
