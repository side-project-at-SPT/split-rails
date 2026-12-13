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

      # 從 (x, y) 往六個方向直線滑行，各自停在撞到東西或出界前的最後一格空地。
      # 回傳每個能動的方向的終點 [x, y]（某方向第一格就不是空地則略過），順序同 NEIGHBOR_OFFSETS。
      # 分割的合法終點只有這些（B-6）；ShowAvailableSplitAction 也用它產生動作。
      def slide_destinations(coord_x:, coord_y:, pastures:)
        empty = pastures.select { |g| g['stack']['amount'].zero? }.to_set { |g| [g['x'], g['y']] }

        NEIGHBOR_OFFSETS.filter_map do |offset|
          destination = slide_end([coord_x, coord_y], offset, empty)
          destination unless destination == [coord_x, coord_y]
        end
      end

      # 從 start 沿 offset 方向一直走，回傳最後一格空地（第一格就不是空地則回傳 start）
      def slide_end(start, offset, empty)
        current = start
        loop do
          following = [current[0] + offset[0], current[1] + offset[1]]
          return current unless empty.include?(following)

          current = following
        end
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
