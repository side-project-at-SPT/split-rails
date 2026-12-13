module Domain
  module SplitGame
    # 一手棋走完之後要做的事，唯一的入口（Phase 6 S-5）。
    #
    # 原本 GameChannel、AI 的 Command::Play／Split、HTTP 的 GamesController 各寫一份，
    # 而且不一致：HTTP 那條路不會觸發下一位玩家（下一位是 AI 時對局會卡住），
    # random_split_stack 也不檢查遊戲是否結束。任何一處漏掉，前端就收不到更新。
    module Turn
      module_function

      # 放置第一疊羊之後：廣播盤面 → 通知輪到誰 → 下一位是自動玩家就讓它走
      def after_place(game:)
        Domain::GameStackPlacedEvent.new(game_id: game.id).dispatch
        Domain::GameTurnStartedEvent.new(game_id: game.id).dispatch
        Domain::SplitGame::Command::Move.trigger_next_player(game:)
      end

      # 分割之後：廣播盤面 → 遊戲結束就記下結果、關局並通知，否則同 after_place 換下一位
      def after_split(game:)
        Domain::GameStackSplittedEvent.new(game_id: game.id).dispatch

        if game.reload.game_phase == 'game_over'
          GameResult.record!(game)
          game.close
          Domain::GameEndEvent.new(game_id: game.id).dispatch
        else
          Domain::GameTurnStartedEvent.new(game_id: game.id).dispatch
          Domain::SplitGame::Command::Move.trigger_next_player(game:)
        end
      end
    end
  end
end
