# 輪到自動玩家（AI）時走一步（Phase 7 S-4b）。
# 原本 Play → Move → Split → Move → … 全程同步，跑在觸發它的 WebSocket handler 裡；
# 改成一手一個 job：AI 走完後 Turn.after_* 再呼叫 Move.trigger_next_player 排下一個。
class AiMoveJob < ApplicationJob
  queue_as :default

  # step_count：排程當下的步數。執行時對局已經往前走（重複執行、過時的 job）就跳過，同一手不會走兩次。
  # 檢查和走棋包在對局那一列的鎖裡：兩個相同的 job 同時跑時，後一個要等前一個走完，
  # 拿到鎖時重新讀到的步數已經不同，就跳過（PR #32 review）
  def perform(game_id, player_id, step_count)
    game = Game.find_by(id: game_id)
    return if game.nil?

    game.with_lock do
      player = game.current_player
      Domain::SplitGame::Command::Move.new(game:, player:).call if my_turn?(game, player, player_id, step_count)
    end
  end

  private

  def my_turn?(game, player, player_id, step_count)
    !game.finished? && game.steps.count == step_count && player && player['id'] == player_id
  end
end
