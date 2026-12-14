require 'rails_helper'

RSpec.describe Domain::SplitGame::Turn do
  include GameStateHelpers

  let(:game) { create_game(players_number: 2).last }

  def stub_event(klass)
    event = instance_double(klass, dispatch: nil)
    allow(klass).to receive(:new).and_return(event)
    event
  end

  before do
    allow(Domain::SplitGame::Command::Move).to receive(:trigger_next_player)
  end

  describe '.after_place' do
    it '廣播盤面、通知輪到誰，並觸發下一位玩家' do
      placed = stub_event(Domain::GameStackPlacedEvent)
      turn_started = stub_event(Domain::GameTurnStartedEvent)

      described_class.after_place(game:)

      expect(placed).to have_received(:dispatch)
      expect(turn_started).to have_received(:dispatch)
      expect(Domain::SplitGame::Command::Move).to have_received(:trigger_next_player).with(game:)
    end
  end

  describe '.after_split' do
    let!(:splitted) { stub_event(Domain::GameStackSplittedEvent) }
    let!(:turn_started) { stub_event(Domain::GameTurnStartedEvent) }
    let!(:game_end) { stub_event(Domain::GameEndEvent) }

    it '遊戲還沒結束時換下一位玩家' do
      described_class.after_split(game:)

      expect(splitted).to have_received(:dispatch)
      expect(turn_started).to have_received(:dispatch)
      expect(game_end).not_to have_received(:dispatch)
      expect(Domain::SplitGame::Command::Move).to have_received(:trigger_next_player).with(game:)
      expect(game.reload).not_to be_finished
    end

    it '遊戲結束時關局並通知結束，不再換人' do
      game.steps << GameStep.new(
        game:, step_number: game.steps.last.step_number + 1, step_type: 'game_over',
        current_player_index: game.current_player_index, pastures: game.pastures,
        game_phase: 'game_over', action: { author: 'system', action_name: 'game_over' }
      )

      described_class.after_split(game:)

      expect(splitted).to have_received(:dispatch)
      expect(game_end).to have_received(:dispatch)
      expect(turn_started).not_to have_received(:dispatch)
      expect(Domain::SplitGame::Command::Move).not_to have_received(:trigger_next_player)
      expect(game.reload).to be_finished
      expect(game.results.count).to eq(game.players.size)
    end

    # PR #32 review：結果原本在關局之前寫，寫入失敗時對局永遠關不掉、前端也收不到結束
    it '結果寫入失敗時，對局照樣關掉並通知結束' do
      game.steps << GameStep.new(
        game:, step_number: game.steps.last.step_number + 1, step_type: 'game_over',
        current_player_index: game.current_player_index, pastures: game.pastures,
        game_phase: 'game_over', action: { author: 'system', action_name: 'game_over' }
      )
      allow(GameResult).to receive(:record!).and_raise(ActiveRecord::StatementInvalid, 'boom')

      expect { described_class.after_split(game:) }.not_to raise_error

      expect(game_end).to have_received(:dispatch)
      expect(game.reload).to be_finished
    end
  end
end
