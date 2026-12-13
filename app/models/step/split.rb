module Step
  class Split < BaseStep
    def initialize(game, params = {})
      super(game, step_type: 'split_stack', **params)
    end

    def exec
      split_stack

      super
    end

    def split_stack
      original_grid = find_pasture(@original_grid)
      target = find_pasture(@destination_grid)

      error = validation_error(original_grid, target)
      errors.add(:base, error) and return if error

      @game_data.action = build_action(original_grid)
      animation_event_params = animation_event_params_for(original_grid) if current_player_is_ai?

      target['stack'] = {
        'color' => @destination_grid['stack']['color'],
        'amount' => @destination_grid['stack']['amount']
      }

      # 先重算 is_blocked，再扣原地的羊數——順序與重構前相同，characterization test 依賴這個行為
      Domain::Common.recalculate_blocked!(around: target, pastures: @previous_pastures)

      original_grid['stack']['amount'] -= target['stack']['amount']
      original_grid['is_blocked'] = true if original_grid['stack']['amount'] == 1

      log_blocked_pastures

      generate_animation_event(**animation_event_params) if current_player_is_ai?

      @game_data.step_number = @game.steps.last.step_number + 1
      @game_data.current_player_index = @game.current_player_index
      @game_data.pastures = @previous_pastures
      @game_data.game_phase = 'split_stack'
    end

    private

    def current_player
      @game.players[@game.current_player_index]
    end

    def current_player_is_ai?
      current_player['role'] == 'ai'
    end

    def find_pasture(grid)
      return nil if grid.nil?

      @previous_pastures.find { |pasture| pasture['x'] == grid['x'] && pasture['y'] == grid['y'] }
    end

    # 分割的所有規則都在這裡檢查（Game#split_stack 不另外驗證）；回傳錯誤訊息，合法時回傳 nil
    def validation_error(original_grid, target)
      return 'The map is not initialized' if @game.game_phase == 'build map'
      return 'The original pasture is not found' unless original_grid
      return 'You can only split your own stack' unless original_grid['stack']['color'] == current_player['color']

      if original_grid['is_blocked'] == true
        log_blocked_origin(original_grid)
        return 'You can only split a stack in a non-blocked pasture'
      end

      return 'You can only split a stack with more than 1 sheep' unless original_grid['stack']['amount'] > 1
      return 'The destination pasture is not found' unless target
      return 'The pasture is already captured' unless target['stack']['amount'].zero?
      unless continuous_path?(original_grid)
        return 'The path between the original grid and the destination grid should be continuous'
      end
      unless (original_grid['stack']['amount'] - @destination_grid['stack']['amount']).positive?
        return 'At least one sheep should be left in the original grid'
      end

      nil
    end

    def build_action(original_grid)
      {
        author: current_player['color'],
        action_name: 'split_stack',
        to_grid: {
          x: @destination_grid['x'],
          y: @destination_grid['y'],
          stack: {
            color: @destination_grid['stack']['color'],
            amount: @destination_grid['stack']['amount']
          }
        },
        from_grid: {
          x: original_grid['x'],
          y: original_grid['y'],
          stack: {
            color: original_grid['stack']['color'],
            amount: original_grid['stack']['amount']
          }
        }
      }
    end

    def animation_event_params_for(original_grid)
      {
        player: current_player,
        from_x: original_grid['x'],
        from_y: original_grid['y'],
        to_x: @destination_grid['x'],
        to_y: @destination_grid['y']
      }
    end

    # 除錯用：列出被包圍的原地與它的鄰居
    def log_blocked_origin(original_grid)
      Rails.logger.warn { "Origin pasture is blocked: #{original_grid}" }
      Domain::Common::NEIGHBOR_OFFSETS.each do |dx, dy|
        neighbor = @previous_pastures.find do |pasture|
          pasture['x'] == original_grid['x'] + dx && pasture['y'] == original_grid['y'] + dy
        end
        Rails.logger.warn { "Neighbor pasture: #{neighbor}" } if neighbor
      end
    end

    def log_blocked_pastures
      blocked = @previous_pastures.select { |g| g['is_blocked'] }
      return if blocked.empty?

      Rails.logger.info { 'The following pastures are blocked' }
      Rails.logger.info { blocked.map { |g| [g['x'], g['y']] } }
    end

    # 終點必須是從原地往六個方向之一直線滑到底的那一格（B-6）。
    # 原本直接回傳 true：只要座標是空地，任何地方都能「跳」過去
    def continuous_path?(original_grid)
      Domain::Common
        .slide_destinations(coord_x: original_grid['x'], coord_y: original_grid['y'], pastures: @previous_pastures)
        .include?([@destination_grid['x'], @destination_grid['y']])
    end

    def generate_animation_event(player:, from_x:, from_y:, to_x:, to_y:)
      custom_event_type = 'move_sheep'.freeze
      GameChannel.broadcast_to(
        @game,
        {
          type: custom_event_type,
          actionPlayer: player['id'],
          character: player['character'],
          direction: 'go',
          from: { x: from_x, y: from_y },
          to: { x: to_x, y: to_y }
        }
      )
    end
  end
end
