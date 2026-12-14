# 一局結束時每位玩家的結果（Phase 7）。
# 排名規則和前端結算畫面（split-front useGame.js）一致：
# 先比佔的格數，同分比最大的相連區塊，兩者都相同就並列同一名次
class GameResult < ApplicationRecord
  belongs_to :game

  class << self
    # 依最後盤面算出並寫入；重複呼叫不會重複寫。
    # 同一位玩家出現兩次時只留一筆，不然 upsert_all 會因為同一列被更新兩次而失敗
    def record!(game)
      players = game.players.uniq { |player| player['id'] }
      rows = compute(players:, pastures: game.pastures).map { |row| row.merge(game_id: game.id) }
      upsert_all(rows, unique_by: %i[game_id player_id]) if rows.any?
    end

    def compute(players:, pastures:)
      rank(players.map { |player| score(player, pastures) })
    end

    # 相連（六角格相鄰）的最大區塊有幾格
    def largest_group(grids)
      remaining = grids.to_set { |g| [g['x'], g['y']] }
      sizes = []
      sizes << flood(remaining, remaining.first) until remaining.empty?
      sizes.max || 0
    end

    private

    def score(player, pastures)
      owned = pastures.select { |g| g['stack']['color'] == player['color'] }
      {
        player_id: player['id'],
        color: player['color'],
        role: player['role'].to_s,
        occupied_count: owned.size,
        largest_group: largest_group(owned)
      }
    end

    # 排序後給名次：名次 = 1 + 比自己好的人數，格數、最大區塊都相同的就並列
    def rank(rows)
      keys = rows.map { |row| ranking_key(row) }
      rows.map { |row| row.merge(rank: 1 + keys.count { |k| (k <=> ranking_key(row)).negative? }) }
          .sort_by { |row| row[:rank] }
    end

    def ranking_key(row) = [-row[:occupied_count], -row[:largest_group]]

    # 從 start 往外擴，把同一區塊的格子從 remaining 拿掉，回傳區塊大小
    def flood(remaining, start)
      remaining.delete(start)
      queue = [start]
      size = 0
      while (coord = queue.shift)
        size += 1
        Domain::Common.neighbor_coordinates(*coord).each do |n|
          queue << [n[:x], n[:y]] if remaining.delete?([n[:x], n[:y]])
        end
      end
      size
    end
  end
end
