class Bot < ApplicationRecord
  belongs_to :owner, class_name: 'Visitor', foreign_key: 'visitor_id'
  has_many :players, class_name: 'Visitor'

  enum :status, { offline: 'offline', online: 'online' }

  def generate_player
    bot = Visitor.new_visitor(name: "#{name} #{SecureRandom.base36(4)}", role: :ai)
    bot.update!(bot: self)
    players << bot
    bot
  end

  def join_room(room)
    ai_player = generate_player
    Domain::SplitRoom::Command::AddAi.new(room:, ai_player:).call
    ai_player.id
  end

  # 輪到這個 bot 放置時通知它的 webhook，回傳 webhook 給的 JSON。
  #
  # 回傳值目前還沒用上（AI 仍然隨機放，Phase 8 才接上），所以任何失敗——連不上、逾時、
  # 4xx/5xx、回傳的不是 JSON——都只記錄下來回傳 nil。原本連不上和 4xx/5xx 有接住，
  # 但回 200 卻不是 JSON 時 response.json 會拋錯，AI 那一手就此中斷，對局停在 AI 的回合（#23）。
  #
  # 沒設定 webhook 就不打。原本會改打 https://ipinfo.io：每一手都對第三方發請求，慢的時候卡滿 5 秒逾時
  def generate_grid_to_place_stack(_info)
    return if webhook_url.blank?

    response = HTTPX.with(headers: { 'accept' => 'application/json' }, timeout: { request_timeout: 5 }).get(webhook_url)
    response.raise_for_status
    response.json
  rescue StandardError => e
    Rails.logger.warn { "Bot #{id} 的 webhook 沒有回傳可用的 JSON：#{e.class}: #{e.message}" }
    nil
  end
end
