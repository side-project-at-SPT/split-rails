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

          notify_bot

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

        # 通知 bot 的 webhook。回傳值還沒用上（Phase 8），失敗也不影響這一手（#23）。
        # NOTE: @player 是 games.players 這個 JSON 欄位裡的 Hash（所有呼叫端
        #       傳的都是 game.current_player），不是 Visitor 記錄，所以不能
        #       直接 .bot。Hash 與 Visitor 都支援 ['id']，這樣兩種都能接。
        def notify_bot
          Visitor.find_by(id: @player['id'])&.bot&.generate_grid_to_place_stack(@game.game_data)
        end

        # 原本被拒絕時只記 log 就回傳：沒有下一步、也沒有人知道，對局停在 AI 的回合（#23）。
        # 改成拋錯，交給 AiMoveJob 重試（重試會重新抽一格）
        def handle_place_stack_result(res)
          raise AiMoveRejectedError, res.errors.full_messages.to_sentence if res.errors.any?

          Domain::SplitGame::Turn.after_place(game: @game)
        end
      end
    end
  end
end
