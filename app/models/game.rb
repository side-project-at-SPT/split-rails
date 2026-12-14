class Game < ApplicationRecord
  belongs_to :room
  has_many :steps, dependent: :destroy, class_name: 'GameStep'
  has_many :player_presences, dependent: :delete_all
  has_many :results, dependent: :delete_all, class_name: 'GameResult'

  FLAG_AUTO_GENERATE_MAP_BY_SYSTEM = true
  PLAYER_COLORS = %w[red blue green yellow].freeze

  class << self
    # 開局沒指定 seed 時用的新 seed
    def new_seed = SecureRandom.random_number(2**31)

    # 在 room 開一局新遊戲：決定玩家順序與顏色、第一位玩家，並產生地圖
    def start!(room:, seed:)
      # 顏色和先手都從同一個 seed 的 Random 抽，同一個 seed 開兩次是同一盤（B-3）
      rng = Random.new(seed)
      game = create do |g|
        g.room = room
        g.seed = seed
        g.players = build_players(room.players, seed:, rng:)
        g.current_player_index = rng.rand(g.players.size)
      end

      game.initialize_map_by_system(seed:) if game.should_initialize_map_by_system?
      game
    end

    # 玩家順序與顏色都由 seed 決定：同一個 seed 開兩次，順序和顏色都一樣（B-3）。
    # 用自己的 Random，不碰全域的亂數狀態。
    # 先依 id 排好再輪轉：room.players 沒有 ORDER BY，Postgres 照實體順序回傳，
    # 準備／取消準備改到那一列時順序就會變（PR #32 review）
    def build_players(visitors, seed:, rng: Random.new(seed))
      colors = PLAYER_COLORS.shuffle(random: rng)
      visitors.sort_by(&:id).rotate(seed).each_with_index.map do |player, i|
        {
          id: player.id,
          nickname: player.nickname,
          color: colors[i],
          character: player.character,
          role: player.role
        }
      end
    end
  end

  def should_initialize_map_by_system?
    FLAG_AUTO_GENERATE_MAP_BY_SYSTEM
  end

  def current_player
    players[current_player_index]
  end

  # [ ]: Search where this method is used
  def close
    update!(is_finished: true)
  end

  def close_by(user: nil)
    Domain::SplitGame::Command::Close.new(game: self, invoker: user).call
    close
  end

  def on_going?
    !is_finished
  end

  def finished?
    is_finished
  end

  def game_phase
    if steps.empty?
      'build map'
    else
      steps.last.game_phase
    end
  end

  def pastures
    if steps.empty?
      []
    else
      steps.last.pastures
    end
  end

  def random_place_stack
    current_player_color = players[current_player_index]['color']

    Step::Play.new(
      self, destination_grid: {
        'x' => rand(5 + players.size),
        'y' => rand(5 + players.size),
        'stack' => {
          'color' => current_player_color
        }
      }
    ).exec
  end

  def place_stack(target_x:, target_y:)
    current_player_color = players[current_player_index]['color']

    Step::Play.new(
      self, destination_grid: {
        'x' => target_x,
        'y' => target_y,
        'stack' => {
          'color' => current_player_color
        }
      }
    ).exec
  end

  def random_split_stack
    current_player_color = players[current_player_index]['color']

    original_grid = pastures.select do |pasture|
      (pasture['stack']['color'] == current_player_color) &&
        pasture['stack']['amount'] > 1 &&
        !pasture['is_blocked']
    end.sample

    # return unless original_grid

    random_amount = (original_grid.present? ? rand(1...original_grid['stack']['amount']) : 1)

    Step::Split.new(
      self, original_grid:, destination_grid: {
        'x' => rand(5 + players.size),
        'y' => rand(5 + players.size),
        'stack' => {
          'color' => current_player_color,
          'amount' => random_amount
        }
      }
    ).exec
  end

  # 驗證全部在 Step::Split 裡（S-2）；這裡只負責找出原地並組參數
  def split_stack(
    origin_x:, origin_y:,
    target_x:, target_y:,
    target_amount:
  )
    original_grid = pastures.find do |pasture|
      (pasture['x'] == origin_x) && (pasture['y'] == origin_y)
    end

    Step::Split.new(
      self,
      original_grid: original_grid || { 'x' => origin_x, 'y' => origin_y },
      destination_grid: {
        'x' => target_x,
        'y' => target_y,
        'stack' => {
          'color' => current_player['color'],
          'amount' => target_amount
        }
      }
    ).exec
  end

  def game_config
    Jbuilder.new do |json|
      json.players_number players.size
      json.players players do |player|
        json.id player['id']
        json.nickname player['nickname']
        json.color player['color']
        json.character player['character']
        json.role player['role']
      end
    end.attributes!
  end

  def game_data(step: nil)
    last_step = step ? steps.find_by(step_number: step) : steps.last
    return {} if last_step.nil?

    Jbuilder.new do |json|
      json.step last_step.step_number
      json.current_player_index current_player_index
      json.phase game_phase
      json.pastures pastures do |pasture|
        json.x pasture['x']
        json.y pasture['y']
        json.is_blocked pasture['is_blocked']
        json.stack do
          json.color pasture['stack']['color']
          json.amount pasture['stack']['amount']
        end
      end
    end.attributes!
  end

  def action
    return {} if steps.empty?

    steps.last.action
  end

  def initialize_map_by_system(seed: nil)
    Step::InitializeMapBySystem.new(self, seed:).exec

    show_map if Rails.env.test?
  end

  def pastures_of_player_color(color)
    pastures.select { |pasture| pasture['stack']['color'] == color }
  end

  private

  def show_map
    grids = {}
    pastures.each do |pasture|
      grids["#{pasture['x']},#{pasture['y']}"] = "#{pasture['x']},#{pasture['y']}"
    end

    # find max x
    max_x = grids.keys.map { |k| k.split(',')[0].to_i }.max
    # find max y
    max_y = grids.keys.map { |k| k.split(',')[1].to_i }.max

    # print the map
    # hint: the map is hexagonal, so we need to adjust the x coordinate
    maps = []
    # 0  1  2  3  4  5  6  7  8  9 10 11 12 13 14 15
    maps << (0..max_x).map { |x| x.to_s.rjust(3).red }.unshift('--').join('  .')
    (0..max_y).each do |y|
      # print the y coordinate
      maps << [[y.to_s.rjust(3).green, '   ' * y].join]
      (0..max_x).each do |x|
        maps.last << (grids["#{x},#{y}"] || '   ')
      end

      maps[-1] = maps.last.join('   ')
    end

    puts maps.join("\n")
  end
end
