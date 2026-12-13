# 輪到自動玩家（AI）時走一步（Phase 7 S-4b）。
# 原本 Play → Move → Split → Move → … 全程同步，跑在觸發它的 WebSocket handler 裡；
# 改成一手一個 job：AI 走完後 Turn.after_* 再呼叫 Move.trigger_next_player 排下一個。
class AiMoveJob < ApplicationJob
  queue_as :default

  # step_count：排程當下的步數。執行時對局已經往前走（重複執行、過時的 job）就跳過，同一手不會走兩次
  def perform(game_id, player_id, step_count)
    game = Game.find_by(id: game_id)
    return if game.nil? || game.finished?
    return unless game.steps.count == step_count

    player = game.current_player
    return unless player && player['id'] == player_id

    Domain::SplitGame::Command::Move.new(game:, player:).call
  end
end
