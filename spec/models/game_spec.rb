require 'rails_helper'

RSpec.describe Game, type: :model do
  # 以指定的盤面覆蓋目前狀態。stacks 形如 { [x, y] => [color, amount, :blocked] }
  def lay_out(game, cells, stacks)
    pastures = cells.map do |(x, y)|
      color, amount, flag = stacks[[x, y]]
      {
        'x' => x, 'y' => y,
        'is_blocked' => flag == :blocked,
        'stack' => { 'color' => color || 'blank', 'amount' => amount || 0 }
      }
    end

    game.steps << GameStep.new(
      game:,
      step_number: game.steps.last.step_number + 1,
      step_type: 'split_stack',
      current_player_index: game.current_player_index,
      pastures:,
      game_phase: 'split_stack'
    )
    game
  end

  describe '#split_stack' do
    let(:game) { create_game(players_number: 2).last }
    let(:my_color) { game.current_player['color'] }
    let(:cells) { [[0, 0], [1, 0], [2, 0]] }

    it '原地的堆已被包圍時回傳錯誤，而不是拋例外' do
      lay_out(game, cells, { [0, 0] => [my_color, 4, :blocked] })

      result = nil
      expect { result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 0, target_amount: 1) }
        .not_to raise_error

      expect(result.errors.full_messages)
        .to include('You can only split a stack in a non-blocked pasture')
    end

    it '原地不存在時回傳錯誤' do
      lay_out(game, cells, {})

      result = game.split_stack(origin_x: 99, origin_y: 99, target_x: 2, target_y: 0, target_amount: 1)

      expect(result.errors.full_messages).to include('The pasture is not found')
    end

    it '原地不是自己的堆時回傳錯誤' do
      opponent = (game.players.map { |p| p['color'] } - [my_color]).first
      lay_out(game, cells, { [0, 0] => [opponent, 4] })

      result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 0, target_amount: 1)

      expect(result.errors.full_messages).to include('You can only split your own stack')
    end

    it '原地只剩一隻時回傳錯誤' do
      lay_out(game, cells, { [0, 0] => [my_color, 1] })

      result = game.split_stack(origin_x: 0, origin_y: 0, target_x: 2, target_y: 0, target_amount: 1)

      expect(result.errors.full_messages)
        .to include('You can only split a stack with more than 1 sheep')
    end
  end
end
