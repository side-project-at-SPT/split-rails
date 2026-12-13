module Domain
  class Common
    # 六角格的六個鄰居（座標差）。順序會影響 connect_grids 等方法的回傳順序，不要調換
    NEIGHBOR_OFFSETS = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, -1], [-1, 1]].freeze

    class << self
      def connect_grids(grid)
        # is connected means that the grid is connected to the grid that shares the same edge
        # the grid is Hexagon
        # the grid coordinate is (x, y)
        # the pseudo axis is a: "x = N", b: "y = N", c: "x + y = N"

        # given the grid coordinate (x, y)
        # output the connected grid coordinate

        grid = grid.with_indifferent_access

        neighbor_coordinates(grid[:x], grid[:y]).map do |g|
          { x: g[:x], y: g[:y], is_blocked: false, stack: { color: 'blank', amount: 0 } }.with_indifferent_access
        end
      end

      def connect_coordinates(coord_x:, coord_y:)
        neighbor_coordinates(coord_x, coord_y)
      end

      def neighbor_coordinates(coord_x, coord_y)
        NEIGHBOR_OFFSETS.map { |dx, dy| { x: coord_x + dx, y: coord_y + dy } }
      end

      def grid_and_its_neighbors_on_the_map(grid, pastures)
        grid = grid.with_indifferent_access
        neighbors = neighbor_coordinates(grid[:x], grid[:y])
                    .filter_map { |g| pastures.find { |pasture| pasture['x'] == g[:x] && pasture['y'] == g[:y] } }
        ([grid] + neighbors).map(&:with_indifferent_access)
      end

      def all_neighbors_capture?(grid, pastures)
        grid = grid.with_indifferent_access
        neighbor_coordinates(grid[:x], grid[:y])
          .filter_map { |g| pastures.find { |pasture| pasture['x'] == g[:x] && pasture['y'] == g[:y] } }
          .all? { |g| g.with_indifferent_access['stack']['amount'].positive? }
      end

      # 放置或分割之後，重算 around 這一格與它六個鄰居的 is_blocked（直接改 pastures 裡的 Hash）
      #
      # 一格被視為 blocked：不是空地，而且（已經 blocked，或只剩一隻羊，或六個鄰居都被佔滿）
      # 已經 blocked 的格子不會再變回 false
      def recalculate_blocked!(around:, pastures:)
        grids_to_check = grid_and_its_neighbors_on_the_map(around, pastures)
        pastures
          .select { |g| grids_to_check.any? { |gtc| g['x'] == gtc['x'] && g['y'] == gtc['y'] } }
          .each { |grid| grid['is_blocked'] = blocked?(grid, pastures) }
      end

      def blocked?(grid, pastures)
        return false if grid['stack']['color'] == 'blank'

        grid['is_blocked'] || grid['stack']['amount'] == 1 || all_neighbors_capture?(grid, pastures)
      end

      def next_available_player_index(current_player_index:, colors:, pastures:)
        available_pastures = []

        counter = 0

        while available_pastures.empty? && counter < colors.size
          current_player_index = (current_player_index + 1) % colors.size
          captured_pastures = pastures.select do |pasture|
            pasture['stack']['color'] == colors[current_player_index]
          end
          available_pastures = captured_pastures.reject { |pasture| pasture['is_blocked'] }
          counter += 1
        end

        if available_pastures.empty?
          -1
        else
          current_player_index
        end
      end
    end
  end
end
