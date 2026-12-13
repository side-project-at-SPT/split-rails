module Api
  module V1
    class RoomsController < BaseController
      before_action :set_room, only: %i[show update destroy bots knock_knock]

      # GET /api/v1/rooms
      def index
        @rooms = Room.where(closed_at: nil).left_outer_joins(:players, :games).distinct.includes(:players, :games)

        render status: :ok
      end

      # GET /api/v1/rooms/:id
      def show
        if @room
          render json: { room: @room }, status: :ok
        else
          render json: { error: 'Room not found' }, status: :not_found
        end
      end

      # POST /api/v1/rooms
      def create
        current_user = Visitor.find(@jwt_request['sub'])
        @room = Room.create!(name: params.fetch(:name, 'New Room'), owner_id: current_user.id)

        Domain::CreateRoomEvent.new(room_id: @room.id).dispatch

        render status: :created
      end

      # DELETE /api/v1/rooms/:id/close
      # 關閉房間
      # https://github.com/side-project-at-SPT/split-rails/issues/10
      def destroy
        case result = Domain::SplitRoom::Command::Close.new(room: @room, user_request: @jwt_request).call.error
        in nil then head :ok
        in Domain::SplitRoom::Command::RoomIsRequired
          render json: { error: 'Room not found' }, status: :not_found
        in Domain::SplitRoom::Command::UserIsRequired
          render json: { error: 'User not found' }, status: :unauthorized
        in Domain::SplitRoom::Command::UserIsNotOwner
          render json: { error: 'You are not the owner of this room' }, status: :forbidden
        else render json: { error: result.message }, status: :unprocessable_entity
        end
      end

      # POST /api/v1/rooms/:id/bots
      # Add a random AI player to the room
      # constraints:
      #  1. request user must be in the same room
      def bots
        response_json = {}
        regexp = %r{/api/v1/rooms/\d+/ai_players}
        if request.path.scan(regexp).any?
          response_json[:warning] = '/api/v1/rooms/:id/ai_players is deprecated. Use /api/v1/rooms/:id/bots instead.'
        end

        unless @room
          return render json: response_json.merge(
            { error: 'Room not found' }
          ), status: :not_found
        end

        user = Visitor.find(@jwt_request['sub'])
        unless @room.players.include?(user)
          return render json: response_json.merge({ error: 'You are not in this room' }),
                        status: :unauthorized
        end

        # if room is full, return error
        return render json: response_json.merge({ error: 'Room is full' }), status: :unprocessable_entity if @room.full?

        bot = Bot.online.sample

        # if no bot is online, return
        return render json: response_json.merge({ message: 'No AI player available', room_id: @room.id }) unless bot

        ai_player_id = bot.join_room(@room)

        render json: response_json.merge(
          {
            message: 'AI player added to the room',
            room_id: @room.id,
            ai_player_id:
          }
        )
      end

      def update
        return render json: { error: 'Room not found' }, status: :not_found unless @room

        user = Visitor.find_by(id: @jwt_request['sub'])
        return render json: { error: 'User not found' }, status: :unauthorized unless user

        unless @room.owner_id == user.id
          return render json: { error: 'You are not the owner of this room' },
                        status: :forbidden
        end

        if @room.update(params.require(:room).permit(:name))
          render json: { message: 'Room updated', room_id: @room.id }, status: :ok
        else
          render json: { error: 'Room not updated' }, status: :unprocessable_entity
        end
      end

      # Provide token to subscribe to the room channel
      def knock_knock
        return render json: { error: 'Room not found' }, status: :not_found unless @room

        user = Visitor.find_by(id: @jwt_request['sub'])
        return render json: { error: 'User not found' }, status: :unauthorized unless user

        return render json: { error: 'Room is full' }, status: :unprocessable_entity if @room.full?

        render json: { token: user.knock_knock(@room) }, status: :ok
      end

      private

      def set_room
        @room = Room.find_by(id: params[:id])
      end
    end
  end
end
