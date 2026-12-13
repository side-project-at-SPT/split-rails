module Api
  module V1
    class BotsController < BaseController
      before_action :set_user
      before_action :set_bot, only: %i[show update destroy]

      def create
        @bot = Bot.new(bot_params)
        @bot.owner = @user
        @bot.save!

        render json: {
          id: @bot.id,
          name: @bot.name,
          webhook_url: @bot.webhook_url,
          concurrent_number: @bot.concurrent_number,
          status: @bot.status
        }, status: :created
      end

      def index
        @bots = Bot.where(owner: @user).select(:id, :name, :webhook_url, :concurrent_number, :status).order(:id)
        render json: { bots: @bots }, status: :ok
      end

      def show
        render json: {
          id: @bot.id,
          name: @bot.name,
          webhook_url: @bot.webhook_url,
          concurrent_number: @bot.concurrent_number,
          status: @bot.status
        }, status: :ok
      end

      def update
        @bot.update!(bot_params)
        head :ok
      end

      def destroy
        @bot.destroy!
        head :no_content
      end

      private

      def bot_params
        # status 讓外部決策服務（jev）在啟動 / 關閉時自行宣告上線狀態：
        #   PATCH /api/v1/bots/:id { "status": "online" }
        # 只有 online 的 bot 會被 RoomsController#bots 選中加入房間。
        params.require(:bot).permit(:name, :webhook_url, :concurrent_number, :status)
      end

      def set_bot
        @bot = Bot.where(owner: @user).find(params[:id])
      end

      def set_user
        @user = Visitor.find_by(id: @jwt_request['sub'])

        render json: { error: 'Failed to authenticate' }, status: :unauthorized unless @user
      end
    end
  end
end
