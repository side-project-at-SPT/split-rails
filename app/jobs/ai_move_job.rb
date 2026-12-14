# 輪到自動玩家（AI）時走一步（Phase 7 S-4b）。
# 原本 Play → Move → Split → Move → … 全程同步，跑在觸發它的 WebSocket handler 裡；
# 改成一手一個 job：AI 走完後 Turn.after_* 再呼叫 Move.trigger_next_player 排下一個。
class AiMoveJob < ApplicationJob
  queue_as :default

  # 走棋時出任何錯（資料庫暫時斷線、規則拒絕了 AI 挑的那一手……），原本 job 就此失敗、沒有人接手，
  # 對局永遠停在 AI 的回合（#23）。改成隔一秒重試：失敗的那一手整個交易會回滾，重試時隨機走法會重新抽。
  # 三次都失敗就放棄：回報錯誤、結束這一局並通知玩家，至少不讓人一直等下去
  ATTEMPTS = 3

  retry_on StandardError, wait: 1.second, attempts: ATTEMPTS do |job, error|
    job.give_up(error)
  end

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

  # 重試用完時由 retry_on 呼叫。和正常結束一樣補上 game_over 這一步並廣播 game_over，
  # 但不記對局結果（這局沒有下完）。對局在重試期間已經往前走或被關掉，就不動它
  def give_up(error)
    game_id, player_id, step_count = arguments
    Rails.error.report(error, handled: true, context: { game_id:, player_id:, step_count: })

    game = Game.find_by(id: game_id)
    return if game.nil?

    game.with_lock do
      next unless my_turn?(game, game.current_player, player_id, step_count)

      Rails.logger.error { "AI 在對局 #{game.id} 連續 #{ATTEMPTS} 次走不出來，結束這一局" }
      game.close_by
      Domain::GameEndEvent.new(game_id: game.id).dispatch
    end
  end

  private

  def my_turn?(game, player, player_id, step_count)
    !game.finished? && game.steps.count == step_count && player && player['id'] == player_id
  end
end
