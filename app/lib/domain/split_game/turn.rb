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

      # 分割之後：廣播盤面 → 遊戲結束就關局、通知、記下結果，否則同 after_place 換下一位
      def after_split(game:)
        Domain::GameStackSplittedEvent.new(game_id: game.id).dispatch

        if game.reload.game_phase == 'game_over'
          game.close
          Domain::GameEndEvent.new(game_id: game.id).dispatch
          record_result(game)
        else
          Domain::GameTurnStartedEvent.new(game_id: game.id).dispatch
          Domain::SplitGame::Command::Move.trigger_next_player(game:)
        end
      end

      # 結果寫不進去不能卡住對局：關局和通知已經在前面做完，這裡失敗只記錄下來（PR #32 review）
      def record_result(game)
        GameResult.record!(game)
      rescue StandardError => e
        Rails.logger.error { "對局 #{game.id} 的結果寫入失敗：#{e.class}: #{e.message}" }
        Rails.error.report(e, handled: true, context: { game_id: game.id })
      end
    end
  end
end
