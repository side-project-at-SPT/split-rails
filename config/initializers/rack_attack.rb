class Rack::Attack
  # 每個 IP 每 5 分鐘最多 100 個請求。
  # /up 給平台的健康檢查打，不算在內，否則健康檢查本身會被擋、容器被誤判成掛掉。
  # 原本寫成 `if req.path.start_with?('/assets')`，變成「只」限流 assets，API 一直沒被限流
  throttle('req/ip', limit: 100, period: 5.minutes) do |req|
    req.ip unless req.path == '/up'
  end

  LOGIN_PATHS = %w[/api/v1/users/login-as-visitor /api/v1/users/login-via-gaas-token].freeze

  # 同一個 IP 1 分鐘內登入 10 次，封鎖 5 分鐘。
  # 原本比對的 /api/v1/login 從來不存在，這條規則一直沒生效
  Rack::Attack.blocklist('blocklist') do |req|
    Rack::Attack::Allow2Ban.filter(req.ip, maxretry: 10, findtime: 1.minute, bantime: 5.minutes) do
      req.ip if LOGIN_PATHS.include?(req.path) && req.post?
    end
  end
end
