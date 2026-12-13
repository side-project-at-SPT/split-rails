# 把對局推進到指定階段的輔助方法，供 channel spec 使用。
module GameStateHelpers
  # 建立一間房、加入指定人數的玩家，並開始一場對局
  def create_game(players_number: 2)
    room = Room.create!(name: "spec-#{SecureRandom.hex(4)}")
    players_number.times do
      room.players << Visitor.create!(
        name: "spec-#{SecureRandom.hex(6)}",
        password: SecureRandom.alphanumeric(16)
      )
    end
    [room, room.start_new_game(seed: 1)]
  end

  # 目前輪到的那位玩家（Visitor 記錄，不是 game.players 裡的 hash）
  def current_visitor(game)
    Visitor.find(game.current_player['id'])
  end

  # 隨便找一格空地。Step::Play 只檢查「該格存在且為空」，不檢查是否在邊緣。
  def any_empty_grid(game)
    game.pastures.find { |g| g['stack']['amount'].zero? }
  end

  # 讓所有玩家各放一疊，把對局推進到 split_stack 階段
  def advance_to_split_phase(game)
    until game.reload.game_phase == 'split_stack'
      grid = any_empty_grid(game)
      raise '沒有空地可以放置' if grid.nil?

      result = game.place_stack(target_x: grid['x'], target_y: grid['y'])
      raise "放置失敗: #{result.errors.full_messages}" if result.errors.any?
    end
    game
  end

  # 目前輪到的玩家的一個合法分割動作
  def any_split_action(game)
    Domain::SplitGame::Query::ShowAvailableSplitAction.new(game:).call.first
  end
end

RSpec.configure do |config|
  config.include GameStateHelpers, type: :channel
  config.include GameStateHelpers, type: :model
  config.include GameStateHelpers, type: :request
end
