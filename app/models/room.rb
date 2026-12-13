class Room < ApplicationRecord
  has_many :visitors_rooms, dependent: :destroy
  has_many :players, through: :visitors_rooms, source: :visitor
  has_many :games

  validates :name, presence: true

  # 開局的邏輯在 Game.start!（Phase 6 S-3）；seed 沒給時用房間的建立時間
  def start_new_game(seed: nil)
    Game.start!(room: self, seed: seed || created_at.to_i)
  end

  def closed?
    closed_at.present?
  end

  def call_gaas_end_game(auth0_token)
    room_id = GaasSession.gaas_room_id(id)
    return unless room_id

    token_to_close_room = if auth0_token.nil?
                            # use reserve gaas token to call gaas end game
                            GaasSession.room_tokens(id)
                          else
                            [auth0_token]
                          end

    token_to_close_room.each do |token|
      uri = URI("https://api.gaas.waterballsa.tw/rooms/#{room_id}:endGame")
      req = Net::HTTP::Post.new uri
      req['Authorization'] = "Bearer #{token}"
      res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
        http.request req
      end
      if res.code.to_i.between?(200, 299)
        GaasSession.clear_room(id)
        Rails.logger.warn { "Successfully end game #{res.body}" }
        return 0
      else
        # do not raise error, just log it
        Rails.logger.warn { "Failed to end game #{res.body}" }
      end
    end

    Rails.logger.warn { 'Failed to end game' }
  end

  def close
    return nil if closed?

    self.closed_at = Time.current
    self.players = []
    save!
  end

  def ready_to_start?
    players = self.players.reload
    Rails.logger.info { "status: #{status}, players: #{players.size}, all ready: #{players.all?(&:ready?)}" }
    if status == 'waiting' && players.size >= 2 && players.all?(&:ready?)
      Rails.logger.info { 'countdown game start' }
      countdown_game_start
      true
    else
      false
    end
  end

  def game_start_countdown
    RoomCountdown.new(id)
  end

  def start_in_seconds
    game_start_countdown.seconds
  end

  def countdown_game_start(seconds: 5)
    game_start_countdown.start!(seconds:)
  end

  def countdown
    Rails.logger.debug("countdown: #{start_in_seconds}")

    return unless start_in_seconds.positive?

    # 剩餘秒數由 game_starts_at 的時間差算出，這裡只要等一秒
    sleep 1
  end

  def status
    if games.last&.on_going?
      'playing'
    elsif start_in_seconds.positive?
      'starting'
    else
      'waiting'
    end
  end

  def full?
    players.size >= 4
  end
end
