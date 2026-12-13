class Domain::SplitGame::Query::ShowAvailableSplitAction
  def initialize(game: nil)
    raise 'game is required' if game.nil?

    @game = game
  end

  def call(print_debug_info: false)
    pastures = @game.game_data['pastures']
    # 只有「自己的、超過一隻、且未被包圍」的堆才可能分割。
    # 分割必須在原地至少留一隻，所以一隻的堆不可能是合法起點；
    # 被包圍的堆則是六個方向都沒有空地。
    # 與 Game#random_split_stack 的過濾條件保持一致。
    splittable = pastures.select do |g|
      g['stack']['color'] == @game.current_player['color'] &&
        g['stack']['amount'] > 1 &&
        !g['is_blocked']
    end

    # 每個方向直線滑到底的那一格就是合法終點（Domain::Common.slide_destinations）
    available_split_actions = splittable.flat_map do |grid|
      Domain::Common.slide_destinations(coord_x: grid['x'], coord_y: grid['y'], pastures:)
                    .map { |x, y| [grid, x, y] }
    end

    pp available_split_actions if print_debug_info

    available_split_actions
  end
end
