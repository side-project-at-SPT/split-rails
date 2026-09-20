# Be sure to restart your server when you modify this file.

# Avoid CORS issues when API is called from the frontend app.
# Handle Cross-Origin Resource Sharing (CORS) in order to accept cross-origin Ajax requests.

# Read more: https://github.com/cyu/rack-cors

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    # frontend_url = /\Ahttps:\/\/split\-sheep\-spt\.zeabur\.app\z/.freeze
    # backend_url = /\Ahttps:\/\/spt\-games\-split\.zeabur\.app\z/.freeze
    origins '*'

    resource '/api/*',
             headers: :any,
             methods: %i[get post put patch delete options head]
  end
end
