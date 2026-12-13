module Api
  module V1
    class GamesController < BaseController
      before_action :find_game, only: %i[show destroy]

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
