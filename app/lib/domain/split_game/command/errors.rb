module Domain
  module SplitGame
    module Command
      module Errors
        class GameRequiredError < StandardError; end
        class PlayerRequiredError < StandardError; end
        class NotCurrentPlayerError < StandardError; end
        class NotAiPlayerError < StandardError; end
        class GamePhaseError < StandardError; end
        # AI 挑的那一手被規則拒絕（AI 只從合法動作裡挑，發生就是有 bug）
        class AiMoveRejectedError < StandardError; end
      end
    end
  end
end
