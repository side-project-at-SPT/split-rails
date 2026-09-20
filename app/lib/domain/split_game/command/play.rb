module Domain
  module SplitGame
    module Command
      class Play
        include Errors

        def initialize(game: nil, player: nil)
          raise GameRequiredError if game.nil?
          raise PlayerRequiredError if player.nil?

          @game = game
          @player = player
        end

        def call
          # if Rails.env.test?
          #   puts 'Running in test environment, skipping AI move'
          #   puts 'show player'
          #   pp @player
          #   # raise 'here'
          # end

          # NOTE: @player 是 games.players 這個 JSON 欄位裡的 Hash（所有呼叫端
          #       傳的都是 game.current_player），不是 Visitor 記錄，所以不能
          #       直接 .bot。Hash 與 Visitor 都支援 ['id']，這樣兩種都能接。
          bot = Visitor.find(@player['id']).bot
          info = @game.game_data
          # debugger
          # pp @game
          res = bot.generate_grid_to_place_stack(info)
          pp res

          # randomly place a stack in boundary
          boundary = Domain::SplitGame::Query::ShowBoundary.new(game: @game).call
          candidate_positions = @game.pastures.select { |pasture| pasture['stack']['amount'].zero? }.select do |pasture|
            boundary.any? { |grid| grid[0] == pasture['x'] && grid[1] == pasture['y'] }
          end
          raise 'No available position to place a stack' if candidate_positions.empty?

          candidate_positions
            .sample
            .then { |grid| @game.place_stack(target_x: grid['x'], target_y: grid['y']) }
            .then { |res| handle_place_stack_result(res) }
        end

        private

        def handle_place_stack_result(res)
          if res.errors.any?
            Rails.logger.error { res.errors.full_messages }
            return
          end

          Domain::GameStackPlacedEvent.new(game_id: @game.id).dispatch
          Domain::GameTurnStartedEvent.new(game_id: @game.id).dispatch

          # trigger the next player to play
          Domain::SplitGame::Command::Move.trigger_next_player(game: @game)
        end
      end
    end
  end
end
