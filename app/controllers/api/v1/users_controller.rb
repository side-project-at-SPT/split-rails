module Api
  module V1
    class UsersController < BaseController
      skip_before_action :load_jwt_request, only: %i[create login_as_visitor]

      # GET /api/v1/users
      def index
        @users = Visitor.all.includes(:room, :lobby_presence)

        render status: :ok
      end

      def login_as_visitor
        user = Visitor.new_visitor
        user.update!(preferences: { nickname: 'guest' })

        render json: { token: user.encode_jwt }, status: :ok
      end

      # POST /api/v1/users
      def create
        # user_params = params.require(:user).permit(:name, :password)
        # name = user_params.fetch(:name)
        # password = user_params.fetch(:password)
        name = params.fetch(:name)
        password = params.fetch(:password)

        user = Visitor.find_or_initialize_by(name:)

        if user.new_record?
          unless password.is_a?(String) && password.length >= 6
            return render json: { error: 'Password must be a string with at least 6 characters' },
                          status: :bad_request
          end
          user.password = password
          user.role = :user
          user.save!

          return render json: { token: user.encode_jwt }, status: :created
        end

        if user.authenticate(password)
          # issue #16: set the old user to correct role
          user.update!(role: :user) if user.role == :guest
          return render json: { token: user.encode_jwt }, status: :ok
        end

        render json: { error: 'Invalid name or password' }, status: :unauthorized
      end

      # GET /api/v1/me
      def show
        # TODO: error handling
        unless @jwt_request&.key?('sub')
          return render json: {
            error: 'No sub in the token'
          }, status: :unauthorized
        end

        user = Visitor.find(@jwt_request['sub'])

        render json: { name: user.name }, status: :ok
      end
    end
  end
end
