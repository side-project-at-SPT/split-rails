module Api
  module V1
    class GamesController < BaseController
      require 'net/http'

      before_action :find_game, only: %i[show destroy]
      skip_before_action :load_jwt_request, only: %i[create]

      # POST /api/v1/games
      # currently the api only used for game_as_a_service to start a game
      # it will create a room and return the room url
      def create
        # print auth info in request header
        Rails.logger.debug { "Authorization: #{request.headers['Authorization']}" }

        # parse params
        Rails.logger.info { "roomId: #{params['roomId']}" }
        players = params['players']
        Rails.logger.info { 'players is empty' } if players.empty?
        players.each do |player|
          Rails.logger.info { 'player' }
          Rails.logger.info { "id: #{player['id']}" }
          Rails.logger.info { "nickName: #{player['nickName']}" }
        end

        room = Room.create!(name: "#{params['players'][0]['nickName']}'s Room")

        # current_time = Time.now.to_i
        $redis.set("gaas_room_id_of:#{room.id}", params['roomId'])
        $redis.expire("gaas_room_id_of:#{room.id}", 60 * 60) # 1 hour

        Domain::CreateRoomEvent.new(room_id: room.id).dispatch

        render json: {
          url: "https://split-sheep-spt.zeabur.app/#/room/#{room.id}"
        }, status: :ok
      end

      # GET /api/v1/games/:id?step=0
      # 查詢目前遊戲狀態
      def show
        @step = params.key?(:step) ? params[:step].to_i : @game.steps.size

        render status: :ok
      end

      # DELETE /api/v1/rooms/:id/game
      # 結束遊戲
      def destroy
        return render json: { error: 'Game is already finished' }, status: :unprocessable_entity if @game.finished?

        @game.close
        render json: { game: @game }, status: :ok
      end

      private

      def find_game
        @game = Game.find_by(id: params[:id])
        return render json: { error: 'Game not found' }, status: :not_found unless @game

        @game
      end
    end
  end
end
