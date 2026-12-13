Rails.application.routes.draw do
  mount Rswag::Ui::Engine => '/api-docs'
  mount Rswag::Api::Engine => '/api-docs'

  namespace :api do
    namespace :v1 do
      resources :users, only: %i[create index] do
        collection do
          post 'login-as-visitor'
          post 'login-via-gaas-token'
          get 'me-via-gaas-token'
        end
      end
      get 'me', to: 'users#show'
      resource :preferences, only: %i[show update]

      resources :rooms, only: %i[index show create update] do
        member do
          get 'knock-knock', to: 'rooms#knock_knock'
          post 'close', to: 'rooms#destroy'
          post 'bots', to: 'rooms#bots'

          # 已標示 deprecated，但前端目前仍在呼叫（split-front 的
          # src/assets/api.js addAiPlayer）。等前端改用 /bots 之後才能移除。
          post 'ai_players', to: 'rooms#bots'
        end
      end
      # 對局的操作只走 WebSocket（GameChannel）；HTTP 只留查詢、GaaS 開局與結束（D-2）
      resources :games, only: %i[show destroy create]
      resources :bots, only: %i[create index update destroy show]
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get 'up' => 'rails/health#show', as: :rails_health_check
end
