class Domain::SplitGame::Command::Split
  def initialize(game: nil, player: nil)
    raise 'game is required' if game.nil?
    raise 'player is required' if player.nil?

    @game = game
    @player = player
  end

  def call
    # if the game is finished, reject
    if @game.finished?
      Rails.logger.info { 'The game is finished?' }
      return
    end

    # if the player is not the current player, reject
    unless @player == @game.current_player
      Rails.logger.info { 'The player is not the current player' }
      return
    end

    # if the player is not a ai player, reject
    unless @player['role'] == 'ai'
      Rails.logger.info { 'The player is not an AI player' }
      return
    end

    # # randomly choose a stack to split
    # candidate_origin_positions = @game.pastures.select do |pasture|
    #   (pasture['stack']['color'] == @player['color']) &&
    #     (pasture['stack']['amount'] >= 2) &&
    #     (!pasture['is_blocked'])
    # end
    # raise 'No available position to split a stack' if candidate_origin_positions.empty?

    # candidate_destination_positions = @game.pastures.select { |pasture| pasture['stack']['amount'].zero? }
    # raise 'No available position to place a stack' if candidate_destination_positions.empty?

    # original_grid = candidate_origin_positions.sample

    # candidate_destination_positions.sample.then do |grid|
    #   @game.split_stack(
    #     origin_x: original_grid['x'],
    #     origin_y: original_grid['y'],
    #     target_x: grid['x'],
    #     target_y: grid['y'],
    #     target_amount: original_grid['stack']['amount'] / 2
    #   )
    # end
    #   .then { |res| handle_split_stack_result(res) }

    # query available split action and randomly choose one
    available_split_actions = Domain::SplitGame::Query::ShowAvailableSplitAction.new(game: @game).call
    raise 'No available split action' if available_split_actions.empty?

    original_grid, target_x, target_y = available_split_actions.sample

    @game.split_stack(
      origin_x: original_grid['x'],
      origin_y: original_grid['y'],
      target_x:,
      target_y:,
      target_amount: original_grid['stack']['amount'] / 2
    ).then { |res| handle_split_stack_result(res) }
  end

  private

  # 原本被拒絕時只記 log 就回傳，對局停在 AI 的回合（#23）。改成拋錯，交給 AiMoveJob 重試（重試會重新抽）
  def handle_split_stack_result(res)
    if res.errors.any?
      raise Domain::SplitGame::Command::Errors::AiMoveRejectedError, res.errors.full_messages.to_sentence
    end

    Domain::SplitGame::Turn.after_split(game: @game)
  end
end
