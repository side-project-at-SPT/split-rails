class Domain::SplitGame::Query::ShowAvailableSplitAction
  def initialize(game: nil)
    raise 'game is required' if game.nil?

    @game = game
  end

  def call(print_debug_info: false)
    directions = [[0, 1], [1, 0], [1, -1], [0, -1], [-1, 0], [-1, 1]]
    available_split_actions = []
    candidates = Set.new(
      @game.game_data['pastures'].select do |g|
        g['stack']['amount'].zero?
      end.map { |g| [g['x'], g['y']] }
    )
    # 只有「自己的、超過一隻、且未被包圍」的堆才可能分割。
    # 分割必須在原地至少留一隻，所以一隻的堆不可能是合法起點；
    # 被包圍的堆則是六個方向都沒有空地。
    # 與 Game#random_split_stack 的過濾條件保持一致。
    splittable = @game.game_data['pastures'].select do |g|
      g['stack']['color'] == @game.current_player['color'] &&
        g['stack']['amount'] > 1 &&
        !g['is_blocked']
    end

    splittable.each do |grid|
      # try six directions
      directions.each do |direction|
        x = grid['x']
        y = grid['y']
        temp_candidates = nil
        loop do
          x += direction[0]
          y += direction[1]
          break unless candidates.include?([x, y])

          temp_candidates = [x, y]
        end

        next unless temp_candidates

        available_split_actions << [grid, temp_candidates[0], temp_candidates[1]]
      end
    end

    pp available_split_actions if print_debug_info

    available_split_actions
  end
end
