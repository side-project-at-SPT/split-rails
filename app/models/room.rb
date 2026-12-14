class Room < ApplicationRecord
  has_many :visitors_rooms, dependent: :destroy
  has_many :players, through: :visitors_rooms, source: :visitor
  has_many :games

  validates :name, presence: true

  # 開局的邏輯在 Game.start!（Phase 6 S-3）。
  # seed 沒給就每局抽一個新的（存在 game 上，可以拿來重現）；原本用房間的建立時間，同一房間每局都是同一盤
  def start_new_game(seed: nil)
    Game.start!(room: self, seed: seed || Game.new_seed)
  end

  def closed?
    closed_at.present?
  end

  def close
    return nil if closed?

    self.closed_at = Time.current
    self.players = []
    save!
  end

  # 可以開局：沒有進行中的對局、至少兩人、全員準備
  def everyone_ready?
    players = self.players.reload
    players.size >= 2 && players.all?(&:ready?) && !games.last&.on_going?
  end

  # 全員準備好、而且沒在倒數時開始倒數；回傳開局時間，不符合（或已經在倒數）就回傳 nil
  def start_countdown_if_ready(seconds: 5)
    return unless everyone_ready?

    game_start_countdown.start!(seconds:)
  end

  def game_start_countdown
    RoomCountdown.new(id)
  end

  def start_in_seconds
    game_start_countdown.seconds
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
