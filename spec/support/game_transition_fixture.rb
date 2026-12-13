# spec/fixtures/game_transitions.json 的讀取與解碼。
#
# fixture 由 `rake fixtures:game_transitions` 產生，記錄數場真實對局的每一步。
# 每格盤面壓成 "x,y,is_blocked,color,amount" 一行字串（完整的巢狀寫法會讓檔案
# 膨脹到 1 MB 以上且 diff 無法閱讀）。
module GameTransitionFixture
  PATH = Rails.root.join('spec/fixtures/game_transitions.json')

  module_function

  def load
    @load ||= JSON.parse(PATH.read)
  end

  def games
    load['games']
  end

  def decode_pastures(rows)
    rows.map do |row|
      x, y, blocked, color, amount = row.split(',')
      {
        'x' => x.to_i,
        'y' => y.to_i,
        'is_blocked' => blocked == '1',
        'stack' => { 'color' => color, 'amount' => amount.to_i }
      }
    end
  end

  # 把盤面差異整理成好讀的形式，失敗時才需要
  def diff_pastures(expected, actual)
    exp = by_coordinate(expected)
    act = by_coordinate(actual)

    (exp.keys | act.keys).sort.filter_map do |key|
      next if exp[key] == act[key]

      "  (#{key[0]},#{key[1]}) 預期 #{describe_grid(exp[key])} / 實際 #{describe_grid(act[key])}"
    end
  end

  def by_coordinate(pastures)
    pastures.to_h { |g| [[g['x'], g['y']], g] }
  end

  def describe_grid(grid)
    return '不存在' if grid.nil?

    "#{grid['stack']['color']}x#{grid['stack']['amount']}#{grid['is_blocked'] ? '(blocked)' : ''}"
  end
end
