module Domain
  module SplitGame
    module Command
      class Move
        include Errors

        AUTOMATED_ROLES = %w[ai test_dummy].freeze

        # 「換下一位玩家」的正確入口。
        #
        # Move 本身是給自動玩家用的，對真人玩家會刻意拋 NotAiPlayerError 當作守衛
        # （見 move_spec）。但「下一位玩家是誰」要到執行時才知道，呼叫端不該假設
        # 一定是 AI——人對人的對局每一步都會踩到那個守衛。
        #
        # 輪到真人時不需要做任何事：對方的客戶端已經透過 GameTurnStartedEvent
        # 收到通知，會自己送出下一步。
        #
        # 輪到自動玩家時排一個 AiMoveJob，不在呼叫端同步走棋（Phase 7 S-4b）。
        def self.trigger_next_player(game:)
          player = game.current_player
          return unless player && player['role'].in?(AUTOMATED_ROLES)

          AiMoveJob.perform_later(game.id, player['id'], game.steps.count)
        end

        def initialize(game: nil, player: nil)
          raise GameRequiredError if game.nil?
          raise PlayerRequiredError if player.nil?

          @game = game
          @player = player

          raise NotAiPlayerError, 'The player is not an AI player' unless @player['role'].in?(AUTOMATED_ROLES)

          return if @player['id'] == @game.current_player['id']

          raise NotCurrentPlayerError,
                "Current player: #{@game.current_player['id']}"

          # # FIXME: Temporarily print the game data for debugging
          # pp "game id: #{@game.id}"
          # pp "game phase: #{@game.game_phase}"
          # pp "current player: #{@game.current_player['nickname']}"
          # pp "incoming player: #{@player['nickname']}"
        end

        def call
          # HACK: Workaround for running test
          return if @player['role'] == 'test_dummy'

          case @game.game_phase
          when 'build_map'
            raise GamePhaseError, 'The game is in build_map phase, and currently not support'
          when 'game_over'
            raise GamePhaseError, 'The game is over'
          when 'game_interrupted'
            raise GamePhaseError, 'The game is over(Interrupted)'
          when 'place_stack'
            place_stack
          when 'split_stack'
            split_stack
          else
            raise GamePhaseError, 'Invalid game phase'
          end
        end

        private

        def place_stack
          Domain::SplitGame::Command::Play.new(game: @game, player: @player).call
        end

        def split_stack
          Domain::SplitGame::Command::Split.new(game: @game, player: @player).call
        end
      end
    end
  end
end
