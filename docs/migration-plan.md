# Split 後端遷移與重構計劃

> 目標：升級 Ruby / Rails 版本、清理重構程式碼，並為外部決策服務（jev）接入鋪路。

## 現況快照

| 項目 | 現值 | 目標 |
|---|---|---|
| Ruby | ~~3.3.4~~ **3.4.13**（2026-12-13） | 3.4.x 最新 patch |
| Rails | ~~7.1.5.1~~ **8.1.4.1**（2026-12-13） | 8.1.x |
| Bundler | 2.5.11 | 隨 Ruby 升級 |
| branch | ~~`feature/issue-17`（領先 main 3 個 WIP commit，未 merge）~~ **已 merge 回 main**（PR #29，2026-12-13） | merge 回 main |
| 測試 | ~~1027 行，5 個檔案是 `pending` 空殼~~ **2,777 行、306 examples**；剩 2 個 `pending` 空殼（2026-12-14） | 核心引擎有 characterization test |
| CI lint | ~~`bundle exec rubocop -f github \|\| true`~~ **`bundle exec rubocop -f github`**，違規會擋 PR | 移除 `\|\| true` |
| Web server | Puma | Puma；Falcon 等 Rails 8.2 發布後再評估（D-6） |
| ActionCable adapter | ~~redis~~ **Solid Cable**（2026-12-13） | **Solid Cable**（存在 Postgres、輪詢，D-7） |
| Redis | ~~`$redis` 存狀態＋cable pub/sub~~ **已拿掉**（2026-12-13） | **拿掉**（Phase 5b） |
| 部署 | Zeabur（2026-10-16 已刪除） | hobby-vm 上的 Dokploy：一個 app＋一個 Postgres |

**版本落差**：Rails 7.1（2023-10）→ 8.1（現行），跨 3 個 minor。Ruby 3.3 → 3.4 跨 1 個 minor。

## 執行原則

1. **一次只做一件事**——每個階段可獨立 revert，不把升級和重構混在同一個 commit。
2. **升級前先有安全網**——目前核心規則引擎（`Step::Play` + `Step::Split`，約 300 行）只有 90 行測試，channel spec 全空。沒有網就升級等於盲跳。
3. **先刪、再升、最後改**——死碼先刪掉可以縮小遷移面積；結構重構放在升級之後，避免在舊版 Rails 上重構完又為新版慣例再改一次。
4. **Rails 逐版升級**——7.1 → 7.2 → 8.0 → 8.1，每版用 `new_framework_defaults_*.rb` 漸進開啟，不要一次跳。
5. **一律在 docker 裡跑，本機不裝 Ruby**（2026-12-13 決定）——計畫裡寫的 `bundle …`、`bin/rails …`、`rspec`
   都是指在 container 裡執行：

   ```bash
   dc() { docker compose -f docker-compose.dev.yml "$@"; }
   dc run --rm app bundle update rails          # 改 Gemfile.lock（bind mount，會寫回 repo）
   dc run --rm app bin/rails app:update
   dc run --rm -e RAILS_ENV=test app bundle exec rspec   # 一定要帶 RAILS_ENV=test，見下方說明
   ```

   ⚠️ **跑測試一定要帶 `-e RAILS_ENV=test`**：compose 把 app 的 `RAILS_ENV` 設成 `development`，
   而 `rails_helper` 是 `ENV['RAILS_ENV'] ||= 'test'`，不帶的話測試會在 **development 資料庫**上跑
   （2026-12-13 發現；之前記錄的基準線是用哪個環境跑的無法確認）。第一次跑之前先
   `dc run --rm -e RAILS_ENV=test app bin/rails db:prepare`。

   gem 裝在 named volume `bundle`（`/usr/local/bundle`），所以 `bundle install`／`update` 不用重建 image；
   **只有換 Ruby 版本時要清掉這個 volume**（見 Phase 2）。

---

## Phase 0.0 — 讓開發環境可重現（docker compose）

**動機**：`docker-compose.dev.yml` 原本是壞的，本機 Ruby 也跑不起來，等於沒有可信的基準點。
所有後續階段的「跑一次測試確認沒壞」都建立在這之上。

### 發現的問題

| # | 問題 | 說明 |
|---|---|---|
| 1 | volume 掛錯路徑 | compose 掛 `.:/app`，但 `Dockerfile` 的 `WORKDIR` 是 `/rails` |
| 2 | 用 production Dockerfile 跑開發 | 該 image 有 `BUNDLE_DEPLOYMENT=1` 和 `BUNDLE_WITHOUT=development`，rubocop / debug / brakeman 都裝不到 |
| 3 | 沒有 redis service | 但 `config/initializers/redis.rb` 的 `$redis` 和 `cable.yml` 都需要它 |
| 4 | 測試資料庫沒配 | 原本靠 `DATABASE_URL`，而它只覆蓋「當前 RAILS_ENV」，`RAILS_ENV=test` 跑測試會連到 development 資料庫 |
| 5 | `.env` 擋住 docker compose | 該檔其實是一段 JS（`const DISCORD_WEBHOOK_URL = "..."`），被誤存成 `.env`；compose 會自動讀它做變數插值而報錯 `key cannot contain a space` |
| 6 | 本機 RVM ruby 3.3.4 的 OpenSSL 壞了 | `Could not load OpenSSL. You must recompile Ruby with OpenSSL support.`（RVM 編譯時連的 openssl 被 homebrew 升級掉） |

### 處理

- [x] **0.0.1** 新增 `Dockerfile.dev` —— 安裝所有 gem group、不做 `assets:precompile`、`WORKDIR /rails`
- [x] **0.0.2** 重寫 `docker-compose.dev.yml` —— app + postgres + redis 三個 service，含 healthcheck 與 `depends_on: condition: service_healthy`
- [x] **0.0.3** `config/database.yml` 改為環境變數驅動（`PG_HOST` / `PG_PORT` / `PG_USERNAME` / `PG_PASSWORD` / `PG_DATABASE` / `PG_DATABASE_TEST`），預設值維持原本的本機行為（`localhost:25432`），dev 與 test 用不同資料庫
- [x] **0.0.4** `config/cable.yml` 的 development 改讀 `REDIS_URL`（原本硬寫 `redis://localhost:6379/1`）
- [x] **0.0.5** `.env` 改名為 `.env.discord.bak`（未刪除；該檔未被 git 追蹤，也沒有任何程式讀它——沒有 dotenv gem，GitHub workflow 用的是 `secrets.*`）
- [x] **0.0.6** 驗證通過：`68 examples, 0 failures, 21 pending`（見下方基準線）
- [x] **0.0.7** 把跑法寫進 `README.md` / `docs/development.md` ✅ 2026-12-14：`docs/development.md` 改寫（第一次、日常指令、注意事項），README 加連結

### 對外 port 對照

本機已有 postgres 佔用 `5432` 與 `25432`、redis 佔用 `6379`，compose 刻意避開：

| service | container | host |
|---|---|---|
| app | 3000 | 3000 |
| db (postgres:14) | 5432 | **25433** |
| redis (redis:7-alpine) | 6379 | **26379** |

### 常用指令

```bash
docker compose -f docker-compose.dev.yml up                                  # 起服務
docker compose -f docker-compose.dev.yml run --rm -e RAILS_ENV=test app bundle exec rspec  # 跑測試（一定要帶 RAILS_ENV=test）
docker compose -f docker-compose.dev.yml exec app bin/rails console          # console
docker compose -f docker-compose.dev.yml down -v                             # 連資料一起清掉
```

> **Ruby 版本**：`Dockerfile.dev` 的 `ARG RUBY_VERSION` 與 `.ruby-version` 一致（目前 3.4.13）。
> 升級時兩處一起改。本機不裝 Ruby（執行原則第 5 點）。

---

## Phase 0 — 建立安全網

**這是兩個目標（升級、重構）的共同前提，必須最先做。**

### 已驗證的測試基準線（2026-09-20，docker compose，Ruby 3.3.4 / Rails 7.1.5.1）

```
68 examples, 0 failures, 21 pending
```

**測試是綠的，但覆蓋率比檔案行數看起來的少很多**：

| 事實 | 數字 |
|---|---|
| 全套 spec 行數 | 1027 |
| 實際執行的 example | 47 → 55（0.1）→ **74**（0.2） |
| **全套 `expect` 呼叫總數** | **32** |
| pending | 21 → 20（0.1）→ **11**（0.2：6 個空殼檔 + `games_spec` 的 5 個） |

`xit` 分佈（**不是條件式的，是直接寫死停用**）：

- ~~`spec/requests/api/v1/rooms_spec.rb` — 3 處~~ ✅ Phase 0.2 已實作
- `spec/requests/api/v1/games_spec.rb` — 5 處 ⚠️ 端點本身是壞的，見 B-9
- ~~`spec/requests/api/v1/preferences_spec.rb` — 3 處~~ ✅ Phase 0.2 已實作
- ~~`spec/requests/api/v1/users_spec.rb` — 3 處~~ ✅ Phase 0.2 已實作
- ~~`spec/lib/domain/split_game/query_spec.rb` — 1 處~~ ✅ Phase 0.1 已處理

> ⚠️ **最後那個最要命**：`ShowAvailableSplitAction`（合法動作產生器，jev 接入的核心）
> 唯一的測試被 `xit` 停用了。

### 更糟的是：有些「通過」的測試其實沒有斷言

`spec/lib/domain/split_game/query_spec.rb:25`：

```ruby
it 'shows the boundary' do
  described_class::ShowBoundary.new(game:).call.eql?(result)   # ← 沒有 expect
end
```

`.eql?` 的回傳值沒有被 `expect` 包起來，所以這個測試只要「不拋例外」就會綠。
它**什麼都沒有驗證**。被 `xit` 的那個 `ShowAvailableSplitAction` 測試同樣如此
（而且 `.eql?(true)` 拿來比對 Array 永遠是 false）。

### 真正有效的測試在哪

- ✅ `spec/models/step_spec.rb`（90 行）—— 真的有斷言，涵蓋「放兩堆 → 分一次 → 羊總數守恆」的 smoke path
- ✅ `spec/lib/domain/common_spec.rb`（78 行）—— 六角座標規則
- ✅ `spec/requests/api/v1/bots_spec.rb`（198 行）—— Bot CRUD 大致有測
- ❌ 規則引擎（`Step::Play` / `Step::Split` 約 300 行）只有上面那個 smoke path
- ❌ 三個 channel spec 全空，而 channel 是實際主要入口
- ~~❌ `ShowAvailableSplitAction` 零有效覆蓋~~ ✅ Phase 0.1 已補（7 個 example）

### 待辦（已依上述事實調整優先序）

- [x] **0.1** ~~讓 `ShowAvailableSplitAction` 有真正的測試~~ ✅ **完成**
      - 解除 `query_spec.rb` 的 `xit`，改用一張形狀簡單到可以手算的地圖
        （一條直線加一個分支），涵蓋滑到底、被擋下、對手的堆、沒有堆、四面被圍
      - `ShowBoundary` 改為真正的斷言。注意它回傳的是 **`Set`** 而非 `Array`，
        原本的 `.eql?(result)` 即使加上 `expect` 也永遠會失敗
      - 顏色一律從 game 讀出，不再硬編碼 `'red'` / `'blue'`——受 B-3 影響，
        硬編碼顏色的測試本質上不穩定
      - **順帶揪出 B-8**（見 1a），已修並留下迴歸測試
      - 基準線變化：`68 → 75 examples, 0 failures, 21 → 20 pending`
- [x] **0.2** ~~清點 14 個 `xit`~~ ✅ **完成（9 個已實作，5 個移交 Phase 1）**

      **結論：這些 `xit` 不是「被停用的測試」，而是 rswag 的文件骨架**——
      `response` 區塊寫了，但 `run_test!` 從來沒補上：

      ```ruby
      response 200, 'ok.' do
        xit                      # ← placeholder
      end
      ```

      對照 `bots_spec.rb` 的可運作寫法是 `let(:payload) { ... }` + `run_test!`。
      所以正確處置是實作它們，刪掉會連 API 文件一起少掉。

      **已實作 9 個**（users 3 / preferences 3 / rooms 3），並補上對應的錯誤情境，
      總計新增 10 個 example。過程中修掉兩個「原本無法實作」的成因：

      - `rooms_spec` 的 `POST /rooms` body 參數叫 `:room`，與最上層的
        `let(:room)`（一筆 Room 記錄）撞名，rswag 會把 AR 物件當 request body 送出
      - `users_spec` 的 body 參數叫 `:user`，同樣與 `let(:user)` 撞名

      兩處都改名為 `:payload`（`in: :body` 的參數名不會出現在 OpenAPI 3 輸出中，
      改名對文件無影響）。

      **`games_spec.rb` 的 5 個移交 Phase 1**——見下方 B-9。
- [x] **0.3** ~~CI 的 rubocop 拿掉 `|| true`~~ ✅ **完成**

      分三步走，`373 → 0` offense：

      1. **修 `.rubocop.yml` 的結構錯誤**（`373 → 261`，未動任何程式碼）
         `Metrics/MethodLength: Max: 25` 原本被巢狀寫在 `AllCops` 底下，
         YAML 結構錯誤導致整段從未生效——實際 Max 一直是預設的 10。
         這就是 49 個 `MethodLength` offense 的來源，移到最上層後降為 11。
         同時把 `spec/**/*` 與 `config/routes.rb` 從 `Metrics/BlockLength` 排除
         （31 個 offense 全部來自此），`bin/**/*` 從 `AllCops` 排除。
      2. **`rubocop -a` 安全自動修正**（`261 → 124`）
         只用 `-a` 不用 `-A`，因此不含任何可能改變語意的修正。
         全是引號統一、空方法、縮排、guard clause、未使用參數加底線。
      3. **`.rubocop_todo.yml` 凍結基準 + CI 拿掉 `|| true`**（`124 → 0`）

      **`NewCops` 設為 `disable`**：CI 的 rubocop 現在是阻擋性閘門，
      若新版 rubocop 一升級就自動啟用新 cop，CI 會無預警變紅。
      Phase 5 全面 `bundle update` 時要記得這件事。

      **需要 `inherit_mode.merge: [Exclude]`**：預設情況下 `.rubocop.yml`
      定義的 `Exclude` 會「覆寫」而非「合併」繼承自 todo 檔的同名設定，
      導致凍結的排除項目失效。

      凍結的 120 項對應到計劃裡既有的條目：`Metrics/*` 共 68 項是規則引擎與
      channel 的複雜度（Phase 6 重構時自然下降）、`Style/GlobalVars` 29 項
      全部是 `$redis`（S-6）。

      > 副作用：`Lint/UnusedMethodArgument` 讓三個既有問題變得顯眼——
      > `Bot#generate_grid_to_place_stack(_info)` 收了盤面卻沒送出去、
      > `Game#valid_position?(_params)` 與 `Step::Split#check_blocked?` 是 stub。
      > Phase 8 真的送出 payload 時，那個底線要記得拿掉。
      - 先跑 `bundle exec rubocop --auto-gen-config` 產生 `.rubocop_todo.yml`，把現存違規凍結成基準
      - 之後新增的違規才會擋 PR
- [x] **0.4** ~~加入 SimpleCov，記錄當前覆蓋率作為基準線~~ ✅ **完成**

      ```
      Line coverage:   873 / 1587  (55.00%)
      Branch coverage: 180 /  379  (47.49%)
      ```

      設定重點（都寫在 `spec/rails_helper.rb`）：

      - SimpleCov 必須在任何應用程式碼被 `require` 之前啟動，所以放在檔案最上方
      - `API_DOC_MODE` 時跳過——產生 swagger 是 dry run，不實際送請求
      - 明確寫出 `cover '{app,lib}/**/*.rb'`：會把「磁碟上存在但測試從未載入」
        的檔案也算進分母。測試環境 `eager_load` 是關閉的，少了它覆蓋率只會
        計算被載入過的檔案而虛高（'rails' profile 已預設同樣的 glob，
        寫出來是為了讓這個前提一目了然）
      - **SimpleCov 1.3 起 `track_files` 更名為 `cover`、`add_filter` 更名為 `skip`**，
        舊名稱只留 deprecation 警告

      **最薄的地方（依覆蓋率排序）**：

      | 檔案 | 覆蓋率 |
      |---|---|
      | `app/channels/room_channel.rb` | 14.3% |
      | `app/channels/game_channel.rb` | 17.4% |
      | `app/channels/lobby_channel.rb` | 29.4% |
      | `app/controllers/api/v1/users_controller.rb` | 43.5% |
      | `app/lib/api/json_web_token.rb` | 50.0% |
      | `app/models/room.rb` | 59.2% |

      > channel 是實際主要入口，卻是覆蓋率最低的三個檔案——直接印證 0.6 的必要性。

      **18 / 61 個檔案在測試中從未被載入**，其中要注意的：

      - ⚠️ `app/lib/domain/split_game/command/split.rb` —— **AI 的分割決策指令，
        也就是之後要呼叫 jev 的地方，零覆蓋**
      - `app/controllers/api/v1/games_controller.rb` —— 對應 B-9
      - `app/channels/application_cable/connection.rb` —— WebSocket 認證
      - `app/lib/domain/game_{created,end,initialized,reset,stack_splitted}_event.rb` —— 5 個事件類別
      - `app/controllers/{games,rooms,visitors,sessions,home}_controller.rb` —— 舊的 HTML controller
      - `app/models/grid.rb`、`app/models/ai_player.rb` —— 死碼（Phase 1 會刪）
- [x] **0.5** ~~用真實對局快照建立 characterization test~~ ✅ **完成**

      三個部分：

      | 檔案 | 作用 |
      |---|---|
      | `lib/tasks/fixtures.rake` | 播放對局並錄下每一步 |
      | `spec/fixtures/game_transitions.json` | 4 場、122 步、242 KB |
      | `spec/characterization/game_transitions_spec.rb` | 逐步重播並比對 |

      **產生方式**：走 `ShowBoundary` / `ShowAvailableSplitAction` 挑合法動作，
      分割數量隨機取 `1..amount-1`（而非固定 `amount / 2`），以涵蓋「分幾隻」這一維。
      4 場涵蓋 2 / 3 / 4 人，全部下到 `game_over`。

      ```bash
      docker compose -f docker-compose.dev.yml run --rm \
        -e RAILS_ENV=test app bin/rails fixtures:game_transitions
      ```

      **驗證比對**：結果盤面、`game_phase`、`current_player_index`、`action` 四項。
      失敗時列出差異的格子。

      **fixture 格式**：每格壓成一行 `"x,y,is_blocked,color,amount"`。
      完整的巢狀寫法會膨脹到 1 MB 以上且 diff 無法閱讀。

      > **這份測試不判斷「行為對不對」，只判斷「行為有沒有變」**——正是升級 Rails
      > 與重構 Step 時需要的安全網。行為若被刻意改變，重新產生 fixture 即可，
      > 但產生後的 diff 必須逐項確認。

      **已用變異測試驗證這張網真的有效**：把 `Step::Split` 裡
      「原地只剩一隻時標記 `is_blocked`」那行拿掉後，測試如預期失敗，
      並明確指出 `(5,1) 預期 redx1(blocked) / 實際 redx1`。

      基準線：`85 → 200 examples`、Line `55.00% → 56.01%`、Branch `47.49% → 49.86%`

      **這份 fixture 之後 jev 的 Python 模擬器可以直接沿用**（見 Phase 8
      「規則有兩份要同步」的風險）——同一份轉換餵給兩邊的引擎，
      任何分岔都會在第一個不一致的 step 被抓出來。

- [x] **0.6** ~~補 channel spec~~ ✅ **完成**

      三個 channel 原本都是 `pending` 空殼，而它們是實際的主要入口（前端只走
      WebSocket），覆蓋率也正好是全專案最低的三個檔案。新增 22 個 example：

      - **GameChannel**：訂閱、放置、分割、不是自己的回合、缺參數、座標不存在，
        並驗證分割後羊的總數守恆
      - **RoomChannel**：訂閱（token 有效 / 無效 / 房間不存在 / 已在房內）、
        選角色、準備與取消準備、房主踢人、非房主不能踢人、離開房間
      - **LobbyChannel**：訂閱與線上名單登記、離線移除、echo 廣播

      新增 `spec/support/game_state_helpers.rb`，並啟用 `spec/support` 自動載入
      （`rails_helper` 裡原本是註解掉的）。

      **順帶發現並修掉 B-10**（見下方）。另記錄一個行為：RoomChannel 對
      「已經在房間裡的人」再次訂閱會 `reject`——**代表斷線重連時無法重新訂閱
      同一個房間**，值得在 Phase 6 一併檢視。

      `Style/GlobalVars` 對 spec 排除：測試需要直接檢查 `$redis` 的狀態，
      而 `$redis` 本身的封裝是 S-6 的工作。

      基準線：`200 → 219 examples`、Line `56.01% → 65.17%`、Branch `49.86% → 57.93%`

**驗收**：`bundle exec rspec` 全綠、覆蓋率基準已記錄、CI lint 不再 `|| true`。

---

## Phase 1 — 止血與清理

低風險，只刪不改（除了幾個明確的 bug），目的是縮小後續遷移面積。

### 1a. 修 Bug

- [x] **B-1** ✅ 已修 —— `app/models/game.rb:138` — `@previous_pastures` 在 `Game` 從未賦值，分割被包圍的堆時會 `NoMethodError`
      - 成因：這段除錯 log 是從 `Step::Split` 複製過來的，那邊有這個 ivar，複製時沒改
      - 修法：改用 `pastures`，或直接刪掉這段 debug log
- [x] **B-7** ✅ 已修 —— `app/channels/game_channel.rb:108` — `player_left_game` 的 redis key 多打一個 `@`
      - `"@game_#{game_id}:#{player_id}:connected"` vs 寫入時的 `"game_#{...}"`
      - 後果：玩家離線狀態刪不掉，`player_is_connected?` 永遠回 true
- [x] **B-2** ✅ 已修 —— Bot 上線機制 —— **已決策：方案 B，由 jev 服務自己宣告**（見 D-1）
      - 問題：`rooms_controller.rb:90` 的 `Bot.online.sample` 永遠找不到 bot，
        因為沒有任何 production 程式碼會把 `bots.status` 設成 `online`（只有 spec 會）
      - 後果：`POST /api/v1/rooms/:id/bots` 永遠回 `"No AI player available"`
      - 修法：`BotsController#bot_params` 的 permit 清單加上 `:status`
        （目前是 `:name, :webhook_url, :concurrent_number`）——就這一行
      - jev 服務啟動時打 `PATCH /api/v1/bots/:id {status: "online"}`，關閉時設回 `offline`
      - 驗收：`spec/requests/api/v1/bot_onboarding_spec.rb` 全程只走公開 API
        （註冊 → 宣告上線 → 被派進房間），不走後門
      - `create` / `show` / `index` 也一併回傳 `status`，呼叫端才能確認

- [x] **B-8** `ShowAvailableSplitAction` 產生不合法的動作 ✅ **已於 Phase 0.1 修正**
      - 原本只用顏色過濾可分割的堆，沒有檢查 `amount > 1` 也沒有檢查 `is_blocked`
      - 分割必須在原地至少留一隻，所以一隻的堆不可能是合法起點；
        被包圍的堆則是六個方向都沒有空地
      - 後果鏈：`Command::Split` 以 `available_split_actions.sample` 挑動作
        → 抽中一隻羊或已被包圍的堆
        → `Game#split_stack` 回傳 error
        → `handle_split_stack_result` 只 log 就 return，不 dispatch `GameTurnStartedEvent`
        → **不觸發下一位玩家，遊戲卡住**
      - `Game#random_split_stack` 早就是正確過濾的，只有這個 query 不一致
      - ⚠️ 對 jev 接入特別關鍵：合法動作清單是要交給外部決策模型的輸入，
        清單裡混進不合法的選項，模型選中就會讓對局停住

- [x] **B-9** `games_spec.rb` 文件化的 5 個端點全是壞的（Phase 0.2 清點時發現） ✅ **完成**：
      `play-unit`／`split` 與不存在的 `GET` 在 1b 刪除，room 巢狀的 `POST`／`DELETE` 在 1b-2 刪除（D-5），
      GaaS 的 `POST /api/v1/games` 在 Phase 5b 隨 GaaS 移除。HTTP 只剩 `GET`／`DELETE /api/v1/games/:id`
      - `GET /api/v1/rooms/{room_id}/game`（查詢目前遊戲狀態）—— **路由根本不存在**。
        swagger 對外發布了一個必定 404 的 API
      - `DELETE /rooms/:id/game`、`POST /rooms/:id/game/play-unit`、`POST /rooms/:id/game/split`
        —— 三者都走 `before_action :find_game`，而它是 `Game.find_by(id: params[:id])`；
        這些路由的 `params[:id]` 是 **room id**，不是 game id。等於拿房間 ID 去找對局
      - `POST /rooms/:id/game`（開始遊戲）→ `games#create`，但該 action 是 GaaS 專用入口：
        `skip_before_action :load_jwt_request`、讀 `params['players']` / `params['roomId']`、
        建立**新房間**並回傳 URL。與「開始遊戲」的標題完全不符，且沒帶 players 會直接炸
      - 處置：`play-unit` / `split` 兩個 endpoint 連同測試刪除（見 B-5）；
        其餘三個先決定要修路由還是改文件，再實作測試

- [x] **B-10** 人對人的對局每一步都拋 `NotAiPlayerError` ✅ **已於 Phase 0.6 修正**
      - `Domain::SplitGame::Command::Move` 是給自動玩家用的，對真人玩家會刻意拋
        `NotAiPlayerError` 當守衛（`move_spec` 明確斷言了這個契約）
      - 但 **5 個呼叫端都無條件呼叫它**來「換下一位玩家」：
        `game_channel.rb:56`（放置後）、`game_channel.rb:101`（分割後）、
        `room_channel.rb:107`（開局觸發第一位玩家）、`command/play.rb:55`、
        `command/split.rb:85`
      - 「下一位玩家是誰」要到執行時才知道，只要下一位是真人就會踩到守衛
        —— **人對人的對局每一步都拋例外，開局時第一位是真人也拋**
      - 那幾行都在最後，所以移動已存檔、事件已廣播，畫面看起來正常，
        但每一步都在 log 裡留下一個例外
      - 修法：保留 `Move` 的契約，新增 `Move.trigger_next_player(game:)` 作為
        「換下一位玩家」的正確入口——輪到真人時直接 return，因為對方的客戶端
        已透過 `GameTurnStartedEvent` 收到通知，會自己送出下一步

- [x] **B-11** AI 一輪到就拋 `NoMethodError`，從來沒能放下第一疊羊 ✅ **已修**
      - `command/play.rb:23` 寫的是 `@player.bot`
      - 但 `@player` 是 `games.players` 這個 JSON 欄位裡的 **Hash**——所有 production
        呼叫端傳的都是 `game.current_player`，而它回的是 `players[current_player_index]`
      - `undefined method 'bot' for an instance of Hash`
      - **測試抓不到的原因**：`play_spec` 傳的是 `Visitor.find(bot.join_room(room))`，
        剛好是 Visitor，與所有真實呼叫端不同
      - 修法：Hash 與 Visitor 都支援 `['id']`，改為 `Visitor.find(@player['id']).bot`

### 1b. 刪死碼 ✅ **完成**

> ⚠️ **教訓：刪除任何對外端點之前，一定要一併 grep `split-front`。**
> 本階段曾把 `POST /rooms/:id/ai_players` 當成 deprecated 死碼刪掉，
> 但前端 `src/assets/api.js` 的 `addAiPlayer` 仍在呼叫它——刪掉會直接
> 弄壞「加入 AI 玩家」按鈕。已還原並在 routes.rb 註明使用中。
> **後端的零引用不代表沒有人在用。**

已刪除（刪除前逐一 grep 確認零引用）：

- `app/models/grid.rb` —— 空 class
- `app/models/ai_player.rb` —— 對應的 `ai_players` 資料表早在 `e19fbb4`
  「🗃️ drop ai_players table」就刪掉了，model 卻留著
- `app/lib/domain/split_room/command/kick_player.rb` —— 內容幾乎全是註解
  （`RoomChannel#kick_player` 是另一回事，有在用也有測試）
- `Game#new_step` —— 零呼叫者，且 `Step` 是 module 不是 class，一執行就炸
- `Game#calculate_current_player_index` —— private，零呼叫者
- `Step::BaseStep#place_pasture` —— `raise 'Not implemented'`，零呼叫者
- `Step::Split#check_blocked?` —— `return false`，零呼叫者
- `LobbyChannel` 的 `"Hello, World!"` 廣播
- `POST /rooms/:id/game/play-unit`、`POST /rooms/:id/game/split`（B-5）
  —— 往 `has_many :steps` 塞 raw Hash，必定 raise；且 `find_game` 拿 room id 當 game id
- API 文件裡的 `GET /rooms/:id/game` —— **路由從未存在**，任何照文件呼叫的
  客戶端都會 404。實際端點是 `GET /api/v1/games/:id`

前端實際使用的端點（已確認，勿刪）：

| 前端函式 | 端點 | 狀態 |
|---|---|---|
| `addAiPlayer` | `POST /rooms/:id/ai_players` | ✅ 使用中 |
| `getGameStatus` | `GET /api/v1/games/:id` | ✅ 使用中 |
| `startGame` | `POST /rooms/:id/game` | ⚠️ 只定義未呼叫，遊戲實際透過 WebSocket 的 `ready` 開始 |

### 1b-2. B-9 的殘留 ✅ **完成**

`POST` / `DELETE /rooms/:id/game` 兩條都已移除。決定的依據是三方證據：

1. **`games#create` 的註解自己寫著 `POST /api/v1/games`**，而且它從 body 讀
   `params['roomId']`、並建立**新房間**——路徑上的 room id 根本用不到。
   這代表 GaaS 呼叫的是扁平路由，不是 room 巢狀那條。
2. **前端沒在用**：`startGame` 只定義未呼叫（遊戲實際透過 WebSocket 的 `ready`
   開始），且完整清點過所有 axios 呼叫，沒有任何 `DELETE .../game`。
3. **`games#destroy` 本來就查不到**：走 `find_game` = `Game.find_by(id: params[:id])`，
   但這條路由的 `params[:id]` 是 room id。

`docs/api_endpoints.md` 原本把這兩條記為正式端點，已更正。
`games_spec` 改為記錄真正存在且前端在用的 `GET /api/v1/games/:id`。

### 1b-3. B-12 —— GaaS 端點的路由殘骸 ✅ **完成**

找 D-5 的答案時才發現的，比 D-5 本身更嚴重：

```ruby
skip_before_action :load_jwt_request, only: %i[create end_game_via_gaas_token]
```

`Api::V1::GamesController` 上**並沒有** `end_game_via_gaas_token` 這個 action。
Rails 7.1 新增的 `raise_on_missing_callback_actions` 在 dev / test 預設開啟，
因此這個 controller 的**每一個請求在開發與測試環境都會拋
`AbstractController::ActionNotFound`**；production 因為該設定為 false 而靜默通過。

> 這解釋了一個矛盾的現象：**前端能正常查詢遊戲狀態，但一寫測試就炸**。

成因是 `15b05f1`「✨ try to implement #3, 2」這次沒做完的重構——它刪掉了
controller 的 `end_game_via_gaas_token`（−36 行），把邏輯搬進
`Room#call_gaas_end_game`（+17 行），改走關閉房間的流程
（`POST /rooms/:id/close` → `SplitRoom::Command::Close` → `call_gaas_end_game`），
卻留下三個殘骸：

1. 路由 `post 'end-game-via-gaas-token'`（指向不存在的 action）
2. 上述 `skip_before_action` 的引用
3. `docs/gaas_integration.md` 仍在宣告舊端點

三者已一併清掉，文件改寫成目前實際的流程，並註明舊端點自 `15b05f1` 起
就沒有作用過。

> ~~⚠️ **這一項需要通知 GaaS 那邊**~~（不必了：GaaS 已下線，整合在 Phase 5b 整個移除）：`docs/gaas_integration.md` 宣告的
> `POST /api/v1/games/:id/end-game-via-gaas-token` 已經壞了很久。若 GaaS
> 仍在呼叫它，結束遊戲的通知一直是失敗的。

### 1c. 收攏分支 ✅ **完成**

- [x] merge `feature/issue-17` 回 `main` ✅ 2026-12-13 與 `chore/rails-8` 一起由 PR #29 merge（`fedc889`）

**1a 驗收** ✅：`spec/requests/ai_game_spec.rb` —— 一局「真人 + AI」的對局
從頭下到 `game_over`。這條路同時踩到本階段修的四個 bug：

| | 問題 | 後果 |
|---|---|---|
| B-2 | 沒有 bot 能上線 | AI 根本加不進房間 |
| B-8 | 合法動作清單有髒資料 | AI 抽中就卡住 |
| B-10 | 換下一位玩家對真人拋錯 | 每一步都在 log 留例外 |
| B-11 | AI 一輪到就拋 `NoMethodError` | 從來沒能放下第一疊羊 |

> 也就是說在 Phase 1a 之前，**含 AI 的對局在任何情況下都跑不起來**。

基準線：`219 → 230 examples`、Line `65.17% → 67.90%`、Branch `57.93% → 60.82%`

---

## Phase 2 — Ruby 3.3.4 → 3.4.9 → 3.4.13 ✅ **完成**（2026-12-13，分支 `chore/ruby-3.4`）

> ⚠️ **3.4.9 有重大 RCE 漏洞（CVE-2026-132825），已再升到 3.4.13**。PR #29 的 CI 由 brakeman 8.1.1
> 的 `Ruby2Shell` 檢查抓到。3.4.9 是本計畫 2026-09 寫下的目標，動手時沒有查當下最新的 patch 版；
> 本機的 brakeman 又是在全面 `bundle update`（brakeman 升到 8.1.1）**之前**跑的，所以沒抓到。
> **教訓：升級時查一次最新 patch 版；brakeman 一律在最後一次 `bundle update` 之後再跑。**
> 以下 2.1～2.4 的記錄是 3.4.9 時做的，升到 3.4.13 後 rspec／rubocop／brakeman／production build 都重跑過。

**先升 Ruby 再升 Rails**：Rails 7.1.5 已支援 Ruby 3.4，可以獨立驗證，把變因分開。
（3.5.0 目前只有 preview1，不納入。本機的 Ruby 版本無關，一律用 docker。）

- [x] **2.1** `.ruby-version` → `ruby-3.4.9`
- [x] **2.2** `Dockerfile` 與 `Dockerfile.dev` 的 `ARG RUBY_VERSION=3.3.4` → `3.4.9`
      - CI 是 `ruby-version: .ruby-version`，不用另外改
- [x] **2.3** 重建 image 並清掉舊的 gem volume，再重建 `Gemfile.lock`（只有 `RUBY VERSION` 一行變動，沒有 gem 版本變化）
      - ⚠️ named volume `bundle` 會蓋掉 image 裡的 `/usr/local/bundle`，裡面是用 Ruby 3.3 編譯的 gem
        （`pg`、`nio4r` 等 native extension），不清掉的話新 image 會載入舊的 `.so`
      - `docker compose -f docker-compose.dev.yml down` → `docker volume rm split-dev_bundle`
        → `docker compose -f docker-compose.dev.yml build` → `… run --rm app bundle install`
- [x] **2.4** 逐項檢查 Ruby 3.4 行為變化
      - **`Hash#inspect` 格式變了**（`{a: 1}` 取代 `{:a=>1}`）→ ✅ 沒有測試在比對 Hash 的 inspect 字串
      - **frozen string literal**：改用 `RUBYOPT=-W:deprecated` 跑全套（Ruby 3.4 的 chilled string
        被原地修改時會發出警告，且不會像 `--enable-frozen-string-literal` 那樣連 gem 一起弄壞）
        → ✅ `app/`、`lib/`、`spec/`、`config/` 沒有任何警告
      - bundled gems 外移：本專案的程式碼沒用到，但 **jbuilder 2.12.0 用了 `ostruct`**，會出現
        「Ruby 4.0 起不再是 default gem」的警告。新版 jbuilder 已經不用 `ostruct`，
        Phase 5.5 全面 `bundle update` 時會一起解決，現在不另外加 `gem "ostruct"`

**實際踩到的**：production `Dockerfile` build 失敗——`Gemfile.lock` 的 `psych 5.1.2` 在 Ruby 3.3.4
是內建版本不用編譯，3.4.9 內建的比較新，5.1.2 要自己編譯，但 build stage 沒有 `libyaml-dev`
（`Dockerfile.dev` 有）。補上之後 build 成功，`bin/rails runner` 在 production（eager load）能開機。

**結果**：

| 項目 | Ruby 3.3.4（升級前） | Ruby 3.4.9 |
|---|---|---|
| rspec（`RAILS_ENV=test`） | 227 examples, 0 failures, 3 pending | 227 examples, 0 failures, 3 pending |
| Line coverage | 70.52% | 70.67% |
| Branch coverage | 58.19% | 54.62% |
| rubocop | — | 143 files, no offenses |
| brakeman | — | 1 個警告：Rails 7.1.5.1 已於 2025-10-01 停止支援（EOLRails） |

- Branch coverage 下降不是測試變少：Ruby 3.4 改用 Prism 解析，分支的計算方式不同，
  分母從 433 變成 465
- examples 從 Phase 1a 記錄的 230 變成 227：之後的 Phase 1b 刪了壞掉的端點與對應的測試，
  這次的數字以升級前後同一套指令量測為準
- ⚠️ **brakeman 的 EOLRails 警告會讓 CI 的 `scan_ruby` 失敗**，跟 Ruby 無關，升到 Rails 7.2（Phase 3）就會消失

### ~~⚠️ 已知地雷：concurrent-ruby × logger~~ ✅ 不受影響（2026-12-13 確認）

> activesupport 7.1.5.1 的 `logger_thread_safe_level.rb` 開頭已經有 `require "logger"`，
> 這個問題只影響 7.0 與更早的 7.1.x。concurrent-ruby 升到 1.3.5 以上也不會開不起來，
> 不需要在 Gemfile 加 `gem "logger"`。以下保留原本的記錄。

`concurrent-ruby` 1.3.5 移除了對 `logger` 的 require，在 Rails 7.1 會導致 boot 失敗：

```
uninitialized constant ActiveSupport::LoggerThreadSafeLevel::Logger
```

目前 `Gemfile.lock` 鎖在 `concurrent-ruby (1.3.4)`，且 `logger (1.6.4)` 已在依賴樹中，**暫時安全**。
若 `bundle update` 後踩到，在 Gemfile 明確加一行 `gem "logger"` 即可。

**驗收**：docker 裡 `rspec` 綠 + CI 綠 + `docker compose -f docker-compose.dev.yml build` 成功。

---

## Phase 3–5 的做法與結果 ✅ **完成**（2026-12-13，分支 `chore/rails-8`）

三個版本都照同一套流程，每一步一個 commit：

1. Gemfile 改版號 → `bundle update rails` → **先跑一次測試**再動設定
2. `bin/rails app:update --force` 讓它全部覆寫，再用 `git diff` **逐檔檢查**：
   引號風格與被蓋掉的手動設定一律還原，只挑真正有用的新設定手動加回去
3. `new_framework_defaults_X_Y.rb` **一次打開一項、各跑一次全套測試**
4. 全綠之後 `load_defaults` 提到新版本、刪掉該檔，再跑 rspec＋rubocop

**每次 `app:update` 都會蓋掉、必須還原的手動設定**（Phase 6 之後若再升級，照這張表檢查）：

| 檔案 | 手動設定 |
|---|---|
| `config/application.rb` | `time_zone = 'Taipei'`、`config.middleware.use Rack::Attack` |
| `config/environments/development.rb` | `RAILS_DEV_CACHE` 分支、`action_cable.allowed_request_origins` |
| `config/environments/production.rb` | `action_cable.allowed_request_origins`、logger 寫法 |
| `config/environments/test.rb` | `public_file_server.enabled` |
| `config/initializers/cors.rb` | `/api/*` 的 CORS（會被整段換成註解） |
| `config/puma.rb` | production 依實體核心數開 workers、development 的 `worker_timeout` |
| `bin/dev` | foreman＋`Procfile.dev`（會被換成單純的 `rails server`） |

**每次都會多出來、要刪掉的檔案**：Active Storage 的三個 migration（專案沒用 Active Storage，
`active_storage/engine` 只是有 require）、`public/406-unsupported-browser.html`（只給 `allow_browser` 用）、
`public/icon.png`／`icon.svg`；8.1 另外會產生 `bin/ci`＋`config/ci.rb`（已有 GitHub Actions，不用）。

**採用的新設定**：

| 版本 | 設定 |
|---|---|
| 7.2 | `filter_parameters` 加 `email`；production `active_record.attributes_for_inspect = [:id]`；`bin/brakeman`、`bin/rubocop` binstub |
| 8.0 | production `silence_healthcheck_path = '/up'`；`public/` 的 400／404／422／500 錯誤頁換成新樣板（原本就是預設頁） |
| 8.1 | `bin/rubocop` 與錯誤頁的新樣板 |

**刻意不採用**：`assume_ssl`（升級不改變部署行為；Dokploy 前面的 Traefik 會傳 `X-Forwarded-Proto`，
現有的 `force_ssl` 就夠）、development 的 `query_log_tags_enabled`、`annotate_rendered_view_with_filenames`、
`verbose_redirect_logs`、mailer 的 `default_url_options`（沒有寄信）。

**逐項開啟的新預設值**（每一項都是 `227 examples, 0 failures`）：

| 版本 | 項目 |
|---|---|
| 7.2 | `enqueue_after_transaction_commit`、`web_image_content_types`、`validate_migration_timestamps`、`postgresql_adapter_decode_dates`、`yjit` |
| 8.0 | `to_time_preserves_timezone = :zone`（`to_time` 的 deprecation 隨之消失）、`strict_freshness`、`Regexp.timeout = 1` |
| 8.1 | `escape_json_responses = false`、`escape_js_separators_in_json = false`、`raise_on_missing_required_finder_order_columns`、`action_on_path_relative_redirect = :raise`、`render_tracker = :ruby`、`remove_hidden_field_autocomplete` |

**最終驗收**：

| 項目 | 結果 |
|---|---|
| rspec（`RAILS_ENV=test`） | 227 examples, 0 failures, 3 pending；deprecation 0 |
| rubocop 1.93 | 143 files, no offenses |
| brakeman 8.1.1 | 0 warnings（EOLRails 警告消失；Ruby 升到 3.4.13 後 Ruby2Shell 警告也消失） |
| production `Dockerfile` | build 成功；接上 Postgres＋Redis 後 `/up` 200、API 未帶 JWT 回 401 |
| 開發環境 | `docker compose up` 後 `/up` 200 |
| CI（PR #29） | 第一次：`scan_ruby` 因 Ruby 3.4.9 的 CVE 失敗 → 升 3.4.13 後重跑 |
| 一場完整對局 | 用腳本模擬前端的 WebSocket 協定下完過（R-3、Phase 7）；**還沒用真的 split-front 跑**。`spec/requests/ai_game_spec.rb` 的「真人＋AI」完整對局測試是綠的 |

> ⚠️ **部署前要設 `WEB_CONCURRENCY`**：`config/puma.rb` 在 production 依「實體核心數」開 workers，
> 在 8 核的開發機上會開 8 個。hobby-vm 是 e2-standard-2，而且 Dokploy 上的記憶體上限通常是 256–384Mi，
> 建議明確設 `WEB_CONCURRENCY=1`（YJIT 在 `load_defaults 7.2` 起預設開啟，也會多吃一點記憶體）。

### Phase 3 — Rails 7.1.5.1 → 7.2.4 ✅

- [x] **3.1** Gemfile → `gem 'rails', '~> 7.2.4'`，`bundle update rails`
- [x] **3.2** `bin/rails app:update`，**逐一檢視 diff，不要全盤接受**
- [x] **3.3** `new_framework_defaults_7_2.rb` **逐項開啟**，每開一項跑一次測試
- [x] **3.4** `load_defaults` 提到 `7.2`，刪掉 `new_framework_defaults_7_2.rb`

### ⚠️ 地雷：`allow_browser`

Rails 7.2 的**新專案樣板**會在 `ApplicationController` 加：

```ruby
allow_browser versions: :modern
```

`app:update` 不會動 `ApplicationController`，但**如果你對照新樣板手動補設定，這一行千萬不要加**。
這是一個 API + WebSocket 專案，加上去會擋掉所有非瀏覽器 client——包括 GaaS、以及之後的 jev 服務。

---

### Phase 4 — Rails 7.2 → 8.0.5.2 ✅

節奏同 Phase 3（`app:update` → `new_framework_defaults_8_0.rb` 逐項開 → 提升 `load_defaults`）。

Rails 8 的重大變化與本專案的關係：

| 變化 | 對本專案的影響 | 建議 |
|---|---|---|
| **Propshaft 取代 Sprockets** | 前端是獨立的 Vue app，Rails 這邊幾乎沒有 asset（只有幾個 erb debug 頁） | 順手評估拿掉 `sprockets-rails` / `importmap-rails` / `turbo-rails` / `stimulus-rails` / `tailwindcss-rails` |
| **Solid Cable 成為 ActionCable 預設** | 本專案用 redis adapter | 升級期間不動；Phase 5b 改用 **Solid Cable**（D-7） |
| **Solid Queue 成為 ActiveJob 預設** | 本專案目前完全沒有 job backend | Phase 7 要引入時，Solid Queue 最省事（不用再加 Sidekiq + 另一個 Redis） |
| **Kamal / Thruster** | 部署在 Dokploy（Zeabur 已於 2026-10-16 刪除） | 不需要 |
| **Ruby >= 3.2 要求** | Phase 2 已滿足 | — |

- [x] **4.1** `bundle update rails` → 8.0.5.2
- [x] **4.2** `bin/rails app:update`，檢視 diff
- [x] **4.3** `new_framework_defaults_8_0.rb` 逐項開
- [x] **4.4** 決定 Sprockets 去留（D-3）——2026-12-13 決定拿掉，連同其他 asset gem 一起移除（見 D-3）
- [x] **4.5** `load_defaults 8.0`

---

### Phase 5 — Rails 8.0 → 8.1.4.1 ✅

- [x] **5.1** `bundle update rails` → 8.1.4.1（Rails 8.2 尚未發布）
- [x] **5.2** `bin/rails app:update`
- [x] **5.3** `new_framework_defaults_8_1.rb` 逐項開
- [x] **5.4** `load_defaults 8.1`；`db/schema.rb` 由 8.1 重新產生（`Schema[8.1]`、`pg_catalog.plpgsql`）
- [x] **5.5** 全面 `bundle update`
      - Gemfile 放寬：`rspec-rails` `~> 6.1` → `~> 8.0`（→ 8.1.0）、`rack-attack` `~> 6.7.0` → `~> 6.8`
      - 大版本跳動：puma 6 → 8.2、redis 5 → 6.1、rubocop 1.64 → 1.93、rspec-rails 6 → 8
      - **`tailwindcss-rails` 鎖在 `~> 2.6`**：4.x 對應 Tailwind v4，設定檔位置與格式都改了，
        production 的 `assets:precompile` 很可能會壞；Rails 這邊只有幾個 erb 除錯頁在用，留給 D-3
        （2026-12-13 已隨 D-3 移除，不再需要升級）
      - `jwt` 維持 2.x：3.x 有破壞性變更，不在升級範圍內
      - rubocop 1.93 讓既有 cop 變嚴，多出 27 個違規，全部 `rubocop -a`（安全修正）。
        `Domain::Common#all_neighbors_capture?` 自動修正後反而更難讀，手動改成等價的 `find`／`filter_map`
      - `ostruct` 警告：jbuilder 升到 2.15 後消失；**rswag-ui 2.17（最新版）仍會觸發**，Ruby 4.0 之前要追

**驗收**：見上方「最終驗收」表——CI 已通過（PR #29）；一場搭配真的前端的完整對局還沒做。

---

## Phase 5b — 拿掉 Redis，全部改用 PostgreSQL ✅ **完成**（2026-12-13）

**目標**：部署只剩一個 Rails app＋一個 Postgres，跟 hobby-vm 上其他服務的模式一樣，
也不用為了 GaaS 的對應資料替 Redis 開 AOF。決策見 D-7。

> ✅ **前提已確認（2026-12-13）**：Activity 版沿用 ActionCable。以下為原文：
> ⚠️ **前提**：Discord Activity 遷移（split-front milestone 001）如果選 Firestore／Supabase
> 做即時同步，ActionCable 會整個拿掉，R-3 就白做。**動手前先確認 Activity 的通訊架構**；
> R-1、R-2 不論哪個方向都用得到。

### `$redis` 的用途盤點（2026-12-13，共 29 處，扣掉 `json_web_token.rb` 註解掉的 3 行）

| 用途 | key | 位置 | 搬去哪（建議） |
|---|---|---|---|
| 開局倒數 | `room_<id>:game_start_in_seconds` | `room.rb`、`room_channel.rb` | `rooms` 加欄位（例如 `starts_at`），倒數改用時間差算 |
| 準備開局旗標 | `room_channel.rb:71`、`:168` 的 key | `room_channel.rb` | 同上，併進 `rooms` |
| 玩家連線狀態（1 小時過期） | `game_<game>:<player>:connected` | `game_channel.rb` | 新表或 `games.players` JSON；過期改用 `updated_at` 判斷 |
| 大廳線上名單 | hash `lobby_channel_users` | `lobby_channel.rb` | 新表 `lobby_presences`；Activity 版拿掉大廳後可以整個刪 |
| GaaS 房間對應（1 小時過期） | `gaas_room_id_of:<room>` | `games_controller.rb`、`room.rb`、`room_channel.rb` | `rooms.gaas_room_id` 欄位 |
| GaaS token | `user:<id>:gaas_auth0_token`、list `room:<id>:gaas_tokens`、`used:<id>:gaas_auth0_token` | `connection.rb`、`room_channel.rb`、`room.rb` | 新表；若 Activity 版不接 GaaS，跟著刪 |
| 地圖產生策略旗標 | `flag_map_generate_strategy` | `step/initialize_map_by_system.rb` | 環境變數或設定表 |

### 待辦

- [x] **R-1 封裝 `$redis`**（原 Phase 6 的 S-6，提前到這裡）——2026-12-13 完成：`RoomCountdown`、`PlayerPresence`、`LobbyPresence`、`GaasSession`、`MapGenerateStrategyFlag`，`$redis` 只剩 `KeyValueStore.redis` 一個入口；key 名稱不變並以測試鎖住
      - 每種用途包成一個物件（例如 `RoomCountdown`、`PlayerPresence`、`GaasSession`），
        key 字串只出現在一個地方（B-7 多打一個 `@` 就是 key 散落各處造成的）
      - 這一步只換寫法、後端仍是 Redis，現有測試＋characterization test 必須全綠
- [x] **R-2 換掉封裝物件的後端**：照上表逐一搬到 Postgres，每種用途一個 commit
      - 2026-12-13 進度：GaaS 以外都搬完——開局倒數（`rooms.game_starts_at`／`game_start_interrupted`）、
        玩家連線狀態（`player_presences`）、大廳線上名單（`lobby_presences`）、地圖策略旗標（環境變數 `MAP_GENERATE_STRATEGY`）
      - **GaaS 先不處理**（使用者 2026-12-13 決定）：`GaasSession` 留在 Redis，所以 R-4 要等 GaaS 有結論才能做完
      - 換後端前先補了開局倒數的特性測試，順手修掉「倒數被取消仍開局」的地雷（中止判斷依賴廣播的回傳值，換 adapter 就壞）
      - ⚠️ 部署前：查 production Redis 的 `flag_map_generate_strategy`，有設的話改設同值的 `MAP_GENERATE_STRATEGY`
      - 「過期」改成寫入時間＋查詢時比對，不靠排程清理
      - 開局倒數改成存 `starts_at` 之後，`Room#countdown` 的 `sleep 1`（S-4a）
        可以改成前端自己倒數、後端只在時間到時檢查一次
- [x] **R-3 ActionCable 改用 Solid Cable**——2026-12-13 完成（Activity 版的通訊確定沿用 ActionCable）：不開獨立 database、與主資料共用；
      多了 `config/initializers/solid_cable.rb` 在 process 結束時寫完批次佇列（4.1 不會自己做）；
      驗收用腳本讓兩個 WebSocket 玩家下完一局取代兩個瀏覽器；事件順序問題記在 `BACKLOG.md`
      - Gemfile 加 `solid_cable`，跑 `bin/rails solid_cable:install`
      - `config/cable.yml` 的 development／production 改成 `adapter: solid_cable`（test 維持 `test`）
      - **要不要開獨立的 cable 資料庫**：Rails 8 樣板預設用 `connects_to` 指向另一個 database。
        部署在 Dokploy 上只有一個 Postgres，建議放在同一個 instance 的另一個 database
        （或直接用 primary，安裝時確認 Solid Cable 是否支援省略 `connects_to`）
      - `polling_interval` 先用預設（0.1 秒）；回合制遊戲感覺不出這個延遲，嫌慢再調
      - `message_retention` 先用預設（1 天），並開 `autotrim`，訊息表不會無限長大
      - 驗收：docker compose 起服務，兩個瀏覽器各開一個玩家下完一局，畫面同步正常
- [x] **R-4 清掉 Redis**——2026-12-13 完成。GaaS 已下線（`api.gaas.waterballsa.tw` NXDOMAIN、Auth0 tenant 403），整合一併移除後 Redis 沒有任何用途：移除 `redis` gem、initializer、`KeyValueStore`、compose 與 CI 的 redis 服務；dev 與 production image 都在沒有 Redis 的環境驗證過
      - Gemfile 移除 `redis`；刪 `config/initializers/redis.rb`
      - `docker-compose.dev.yml` 拿掉 redis service 與 `REDIS_URL`
      - `.rubocop_todo.yml` 裡 `Style/GlobalVars` 的 29 項跟著消失
      - 文件（`docs/realtime_channels.md`、`docs/gaas_integration.md`、`docs/system_architecture.md`）改寫

### 廣播大小實測（2026-12-13）

最大的廣播是 `stack_splitted`／`stack_placed`：每一步都送整張盤面（`game_config`＋`game_data`＋`action`）。
用 characterization fixture 的 4 場、122 步照同樣的結構組出 JSON 量測：

| 人數 | 格數 | 大小 |
|---|---|---|
| 2 | 32 | 約 2.6 KB |
| 3 | 48 | 約 3.8 KB |
| 4 | 64 | 約 5.0 KB（全部步驟中最大 5,154 bytes） |

這份量測原本是為了評估 postgresql adapter（NOTIFY 每則上限 8,000 bytes）。
改用 Solid Cable 後沒有這個限制，但每一步都寫一筆約 5 KB 的訊息進資料表；
訊息量大到有感時，可以改成廣播只送「有變化的格子」或只送事件通知、讓前端 `GET /api/v1/games/:id`。

---

## Phase 6 — 結構重構 ✅ **完成**（2026-12-13，PR #30）

升級完成後再做，避免在舊版 Rails 上重構完又改一次。

- [x] **S-1 抽出 `is_blocked` 重算**（最優先）——2026-12-13 完成：`Domain::Common.recalculate_blocked!`，鄰居座標收成 `NEIGHBOR_OFFSETS`
      - `step/play.rb:64-82` 和 `step/split.rb:118-136` 是**逐字相同**的一段
      - 程式碼裡自己標了 `# FIXME: duplicated code, should be extracted to a method`
      - 抽成 `Domain::Common.recalculate_blocked!(around:, pastures:)`，成為唯一來源
      - 理由：之後 jev 服務的 Python 模擬器還要再寫第三份，來源必須先收斂成一份
- [x] **S-2 驗證邏輯收斂**——2026-12-13 完成；順手修掉 `random_split_stack` 沒有可分割的堆時 `NoMethodError`
      - `Game#split_stack` 和 `Step::Split#split_stack` 各做一次顏色歸屬 / blocked / amount > 1 檢查
      - 收斂到 `Step::Split` 一處，`Game#split_stack` 變薄
- [x] **S-5 事件 dispatch 收斂**——2026-12-13 完成：`Domain::SplitGame::Turn.after_place`／`after_split`
      - `GameStackPlacedEvent` + `GameTurnStartedEvent` 在 `games_controller`、`game_channel`、`command/play.rb` 各寫一次
      - 任何一處漏掉，前端就收不到更新 → 收進 Step 層或 command 層
- [x] **S-3 `Room` → `Game` 職責搬移**——2026-12-13 完成：`Game.start!`、`Game.build_players`；`Room#start_new_game` 留一行委派
      - `generate_players` / `start_new_game` 上面都掛著 `# TODO: move to Game model`
- [x] ~~**S-6 封裝 `$redis`**~~ → 移到 Phase 5b 的 R-1
      - 房間倒數、GaaS token、大廳線上名單、地圖策略旗標全靠全域變數，key 字串散落各處
      - （B-7 那個多打的 `@` 就是這樣來的）
- [x] **S-7 決定入口架構**——2026-12-13 依 D-2 完成：對局操作只走 WebSocket，6 個 HTTP 操作端點與 Rails 的 HTML 除錯介面一起移除
      - 同一操作有 HTTP（`games_controller#place_stack`）和 WebSocket（`game_channel#place_stack`）兩條路
      - 行為還不一致：channel 版會 `reload` 且驗 current_player，controller 版不驗
      - 前端實際只用 WebSocket
- [x] **B-6 實作移動合法性驗證**——2026-12-13 完成：分割終點必須是直線滑到底的那一格，規則與 `ShowAvailableSplitAction` 共用 `Domain::Common.slide_destinations`；`valid_position?`（零呼叫者）刪除
      - `step/split.rb:158` `continuous_path?` 直接 `return true`（第 82 行還留著 TODO）
      - `game.rb:42` `valid_position?` 直接 `return true`
      - 目前沒出事是因為只有內部正確的 `ShowAvailableSplitAction` 在餵座標
      - **接上外部服務前必須處理**——建議做成 legal-actions whitelist 比對（比實作路徑演算法快，且能順帶處理「模型回垃圾就降級」）

---

## Phase 7 — 非同步化與可重現性 ✅ **完成**（2026-12-13）

這一階段是 jev 實驗的前提，不屬於「整理」，但排在這裡收尾。

- [x] **S-4a** `Room#countdown` 的 `sleep 1`（`room.rb:105`）——2026-12-13 完成：倒數與開局搬到 `GameStartCountdownJob`（Solid Queue），`RoomChannel#ready` 只排 job；順手修掉「倒數被有人加入房間清掉後仍開局」
      - 被 `room_channel#ready` 的 while loop 呼叫，開局倒數 5 秒期間佔住一條 ActionCable 執行緒
- [x] **S-4b** AI 遞迴鏈改走 ActiveJob——2026-12-13 完成：`Move.trigger_next_player` 輪到 AI 時排 `AiMoveJob`，一手一個 job；
      job 帶排程當下的步數，過時或重複執行就跳過。dev 實測 AI 對 AI 由 job 一路下到 game_over
      - `Play → Move → Split → Move → …` 目前全程同步，跑在 WebSocket handler 內
      - 這是 memo 實驗二（Depth 2/3）的天花板
- [x] **B-3 / B-4 可重現的隨機**——2026-12-13 完成：顏色 `shuffle(random: Random.new(seed))`、地圖用自己的 `Random.new(seed)`，拿掉 `srand`；
      測試鎖定「同 seed 兩次同一盤（兩種地圖策略）」與「開局不動全域亂數」。同 seed 的地圖與修改前相同（`Random.new(seed)` 與 `srand(seed)` 序列一致）。
      先手（見下方）2026-12-13 使用者決定改成依 seed：從同一個 `Random.new(seed)` 抽（先抽顏色再抽先手），地圖初始化不再把先手往後推一位
      - `Room#generate_players` 的 `COLOR.shuffle` 完全不吃 seed
      - `srand(@seed)` 在 `initialize_map_by_system` 才呼叫，執行順序在 `generate_players` **之後**
      - 後果：同一 seed 開兩次，地圖一樣但顏色分配不同 → **無法重現對局**
      - 另外 `srand` 汙染全域 RNG，多場並行時會互相干擾
      - 修法：改用 `Random.new(seed)` 局部產生器，seed 貫穿 `generate_players` + 地圖生成
      - **這是 memo 實驗三（對同一盤面比較不同策略）的硬前提**
      - 2026-12-13 S-4b 時發現：**兩人局的先手永遠是 `room.players` 的第一位，不隨 seed 變**。
        玩家順序依 seed 輪轉、先手 index `(seed×13+17) % 2` 也依 seed 的奇偶變，兩者剛好抵消；
        建地圖那一步再往後推一位。三人以上才會隨 seed 變
        → 已修（見上方 B-3 / B-4）
      - ~~`room.players` 沒指定排序，實際上依 visitor id~~（**錯**，PR #32 review 指出）：沒有 ORDER BY 時 Postgres 照實體順序回傳，
        準備／取消準備改到 visitors_rooms 那一列時順序就會變。`build_players` 改成先依 id 排序再輪轉
- [x] **對局結果落盤**——2026-12-13 完成：`game_results` 表（每局每位玩家一列：顏色、角色、佔格數、最大相連區塊、名次），
      `Turn.after_split` 偵測到 game_over 時寫入。名次規則照前端結算畫面（先比格數、再比最大區塊、都同就並列）。
      中途關閉（game_interrupted）的對局不寫
      - 目前 `games` 只有 `is_finished`，沒有勝負 / 佔格數
      - memo 第 4 點「線上學習」需要這個

### PR #32 review 修正（2026-12-14）

獨立 review 找到 7 個問題，全部在 PR #32 修掉，每項都有測試，並確認改回舊寫法時測試會失敗。

| # | 問題 | 修法 |
|---|---|---|
| 1 | 同一個房間每局都是同一盤（seed 預設用房間建立時間，B-3 之後連顏色都固定） | 每局抽新 seed，存在 `games.seed` |
| 2 | `room.players` 沒有 ORDER BY，同 seed 不保證同一盤 | `build_players` 先依 id 排序 |
| 3 | 倒數 job 重複或重跑會開第二局（開局時間開局後沒清掉） | `RoomCountdown#claim!`：帶條件的 UPDATE，同一輪只有一個 job 領得到；`start!` 也改成正在倒數就不開始新一輪 |
| 4 | job 晚到（開局時間已過）時跳過取消檢查，直接開局 | 時間到時先看打斷旗標、是否全員準備、是否晚超過 `LATE_LIMIT`（10 秒），不符合就取消 |
| 5 | `sleep` 只是從 ActionCable 搬到 worker，佔住 worker 執行緒 | 一秒一個 job：廣播剩餘秒數後排下一秒的 job，不 sleep |
| 6 | 結果寫入在關局之前，寫入失敗時對局關不掉、前端收不到結束 | 先關局、通知，再寫結果（失敗只記錄）；同一玩家重複時只寫一筆 |
| 7 | `AiMoveJob` 先檢查再走棋沒有鎖，同時兩份會各走一步 | 檢查和走棋包在 `game.with_lock` 裡 |

附帶的行為變化：倒數時間到時若不是全員準備（例如倒數中有人加入），這一輪取消，不再照樣開局。

---

## Phase 8 — jev 接入（另立計劃，此處僅列相依）

接入前必須完成的前置項：

| 前置 | 在哪個 Phase |
|---|---|
| Bot 上線機制可用（jev 啟動時 `PATCH` 設 online） | Phase 1（B-2） |
| 移動合法性 whitelist | Phase 6（B-6） |
| 對局可重現 | Phase 7（B-3/B-4） |
| `Bot#generate_grid_to_place_stack` 改 POST + 真的送 body | Phase 8 |
| `Game#game_data` 補 players / 自己的顏色 / legal_actions | Phase 8 |
| `ShowAvailableSplitAction` 補「分幾隻」這一維 | Phase 8 |
| `command/play.rb` / `command/split.rb` 真的採用 webhook 回傳值 | Phase 8 |

> 註：`Game#game_config` 已經存在且已隨事件廣播（players 含 id / nickname / color / character / role），
> 補 `game_data` 時可直接沿用，不必重寫。

> 註（#23，2026-12-14）：webhook 目前只是「通知」——沒設定就不打（原本會改打 `https://ipinfo.io`），
> 連不上、逾時、4xx/5xx、回傳的不是 JSON 都只記錄、回傳 nil，AI 照樣隨機走。
> `AiMoveJob` 失敗會隔一秒重試，三次都失敗就結束這一局並廣播 `game_over`（不記對局結果）。
> Phase 8 開始採用回傳值時要注意兩件事：
> 1. webhook 給的動作不合法或打不通時，要退回隨機合法動作，不能讓整手失敗
> 2. 目前 webhook 是在 `AiMoveJob` 的 `game.with_lock` 裡打的，最多佔住對局那一列 5 秒；
>    改成先在鎖外問 webhook、拿到答案再進鎖檢查並走棋

---

## 決策點

### D-1　Bot 上線機制怎麼做？　✅ **已決定：方案 B**

> **結論**：由 jev 服務自己宣告上線／下線。Rails 只需在 `BotsController#bot_params` 的
> permit 清單加上 `:status`。

| 方案 | 說明 | |
|---|---|---|
| A. 建立時預設 `online` | 最簡單，但 jev 服務掛掉時 Rails 不知道，照樣派它上場，每手 timeout 5 秒後 fallback 隨機 | |
| **B. jev 服務啟動時打 `PATCH /api/v1/bots/:id` 設 online** | **成本一行 permit。把「這個 bot 能不能用」的判斷交給唯一知道答案的一方** | ✅ |
| C. 加 heartbeat endpoint + TTL | 最完整，能正確處理 `kill -9`，但現階段過度設計 | |

**已知限制**：方案 B 在服務被 `kill -9` 時會永遠停在 `online`。等 Phase 8 真的接上 jev、
確認會踩到這個問題時，再往上疊 heartbeat（C 是疊在 B 上面，不是重做）。

**附帶問題（Phase 8 再處理）**：`Bot.online.sample` 是從全系統的 online bot 隨機挑，
不分擁有者、不分策略。memo 實驗三要比較不同策略時，會需要能指定加哪一個 bot 進房間。

### D-5　room 巢狀的 game 路由怎麼處理？　✅ **已決定：方案 A（兩條都刪）**

| 方案 | 說明 |
|---|---|
| A. 兩條都刪，統一用 `/api/v1/games/:id` | 前端沒在用；但 `POST` 那條可能是 GaaS 的入口，無法從 repo 內確認 |
| B. 修好它們 | `find_game` 對 room 巢狀路由改用 `room.games.last`；保留兩套入口，但要維護兩份 |
| C. 只修 `DELETE`，`POST` 保留給 GaaS 並改文件說明真實行為 | 風險最低，但「兩套入口」的問題留著 |

> **答案在 `games#create` 的註解裡**：`# POST /api/v1/games`。
> 佐證是該 action 從 body 讀 `params['roomId']` 並建立新房間——
> 路徑上的 room id 用不到，所以 GaaS 呼叫的必然是扁平路由。

### D-2　HTTP API 那套要不要留？（影響 Phase 6 S-7）　✅ **已決定：不留**（2026-12-13）

前端只用 WebSocket。`games_controller` 的 `place_stack` / `split_stack` 是重複實作且驗證較弱。

**已決定（2026-12-13）：不留。** 6 個 HTTP 操作端點全刪；唯一在用 `*-automatically` 的 Rails HTML 除錯介面也一起刪，之後有需要再重新設計。
HTTP 只剩 `POST /games`（GaaS）、`GET`、`DELETE`；`POST /games` 之後也在 Phase 5b 隨 GaaS 移除。拿掉 HTML 登入後，API 與 ActionCable 的 `_split_session` cookie 分支也移除，只認 JWT。

### D-3　Sprockets 要不要拿掉？（影響 Phase 4）　✅ **已決定：拿掉，不換成 Propshaft**（2026-12-13）

前端是獨立 Vue app，Rails 這邊只有幾個 erb debug 頁（2026-12-13 已隨 D-2 刪除，現在只剩 layout 與 importmap 的空殼）。拿掉 `sprockets-rails` + `importmap-rails` + `turbo-rails` + `stimulus-rails` + `tailwindcss-rails` 可以大幅簡化 Dockerfile（省掉 `assets:precompile`）。

**已決定（2026-12-13）：拿掉，不換成 Propshaft。** 5 個 gem 全部移除，`jbuilder` 留著（API 的 JSON 由它產生）。
同時刪掉 `app/assets`、`app/javascript`、`vendor/javascript`、`config/importmap.rb`、`config/initializers/assets.rb`、
`config/tailwind.config.js`、application layout、`Procfile.dev`、`bin/importmap`；Dockerfile 不再跑 `assets:precompile`；
`bin/dev` 改成直接 `rails server`。Swagger UI（`/api-docs`）由 rswag-ui 自己提供靜態檔，不受影響。

### D-4　ActiveJob backend 選哪個？（影響 Phase 7）　✅ **已決定：Solid Queue（PostgreSQL）**（2026-12-13）

Solid Queue（Rails 8 預設，用現有 PostgreSQL，不用加元件）vs Sidekiq（生態成熟，但要再一個 Redis）。

選 Solid Queue：Phase 5b 剛把 Redis 拿掉，Sidekiq 會把它加回來。做法跟 Solid Cable 一致——
不開獨立的 queue database（安裝產生的 `db/queue_schema.rb` 改成一般 migration 放主資料庫）；
worker 由 `config/puma.rb` 的 `plugin :solid_queue` 帶起（fork 出 supervisor／dispatcher／worker），部署仍只有一個容器。
只想跑 web 時設 `SOLID_QUEUE_IN_PUMA=false`，另外用 `bin/jobs`。development 也用 Solid Queue，test 維持測試用 adapter。
已完成的 job 由 `config/recurring.yml` 每小時清一次（production）。

### D-6　Web server 用 Puma 還是 Falcon？　✅ **已決定：先用 Puma，Falcon 延後**（2026-12-13）

想用 Falcon（fiber-based），但 split 的主要入口是 ActionCable 的 WebSocket，目前卡在這裡：

- 官方整合 [falcon-rails](https://github.com/socketry/falcon-rails) 要求 Rails ≥ 8.0，並且**硬性依賴 async-cable**
- [async-cable](https://github.com/socketry/async-cable) 的 README 自稱 proof-of-concept；
  預設分支的 gemspec 鎖 `actioncable >= 8.2.0.alpha`，需要
  [rails#50979](https://github.com/rails/rails/pull/50979) 的 `ActionCable::Server::Socket`，
  **已發布的 Rails 8.0／8.1 裝不起來**（README 另一段說 ≤ 8.1 可以用 `actioncable-next`，與 gemspec 矛盾，未確認）
- 原生 ActionCable 不靠 async-cable 能不能跑在 Falcon 上，文件沒有說明

| 方案 | |
|---|---|
| **A. Puma 升到 Rails 8.1，等 Rails 8.2 發布、async-cable 穩定後再換 Falcon** | ✅ 換 server 只動 Gemfile 與啟動指令，之後再換成本低 |
| B. 現在就上 Falcon，搭 `actioncable-next` 或 Rails main | 依賴 PoC 與未發布版本 |
| C. HTTP 用 Falcon、WebSocket 交給 AnyCable | 多一個元件，AnyCable 還要自己的 broker |
| D. 拿掉 ActionCable，用 `async-websocket` 自己寫 | 等於重寫三個 channel 與前端連線 |

**重新評估的時機**：Rails 8.2 正式發布，且 async-cable 拿掉 proof-of-concept 標示。
Falcon 對本專案的實際好處（開局倒數 `sleep 1`、AI 同步遞迴不再佔住執行緒）
有一部分會被 Phase 7 的 ActiveJob 化與 R-2 的倒數改寫先解決。

### D-7　ActionCable 的 pub/sub 用什麼？　✅ **已決定：Solid Cable**（2026-12-13）

| 方案 | 原理 | 延遲 | 限制 | |
|---|---|---|---|---|
| redis（現狀） | Redis pub/sub | 最低 | 多一個 Redis 要維運 | |
| postgresql | Postgres LISTEN/NOTIFY | 幾乎即時 | **每則訊息 ≤ 8,000 bytes**（實測最大 5,154，只剩約 35% 空間）；每個 process 佔一條專用連線 | 曾選定，後改 |
| **Solid Cable** | 訊息寫進資料表、定時輪詢（[solid_cable](https://github.com/rails/solid_cable)） | 輪詢間隔（預設 0.1 秒） | 間隔越短 DB 負擔越大 | ✅ |
| async | 同 process 記憶體 | 即時 | 只能單一 process，官方定位為開發用 | |

選 Solid Cable 的理由：Rails 8 的預設、不用加元件、沒有訊息大小限制；回合制遊戲不在意 0.1 秒的輪詢延遲。
postgresql adapter 一度選定，但 8,000 bytes 的上限只剩約 35% 空間，之後加大地圖或在廣播裡加欄位就會撞到。

---

## 風險清單

| 風險 | 階段 | 緩解 |
|---|---|---|
| 核心引擎無測試，重構後行為悄悄改變 | 全程 | Phase 0.5 的 characterization test 是唯一保險 |
| ~~`concurrent-ruby` 1.3.5 導致 Rails 7.1 boot 失敗~~ | Phase 2 | 不受影響（activesupport 7.1.5.1 已修） |
| production 的 Puma 依核心數開太多 worker，超出 Dokploy 記憶體上限 | 部署 | 設 `WEB_CONCURRENCY=1` |
| 誤加 `allow_browser` 擋掉 API / WebSocket client | Phase 3 | 不要動 `ApplicationController` |
| `app:update` 覆蓋手動調整的 config | Phase 3/4/5 | 逐一檢視 diff，不用 `--force` |
| 一次開啟太多 framework defaults，出錯難定位 | Phase 3/4/5 | `new_framework_defaults_*.rb` 逐項開，每項跑一次測試 |
| Solid Cable 的輪詢與訊息表造成 DB 負擔 | Phase 5b 之後 | 預設 0.1 秒輪詢＋`autotrim`；有感時再調 `polling_interval` 或縮小廣播內容 |
| ~~Discord Activity 若改用 Firestore／Supabase，Phase 5b 的 R-3 白做~~ | Phase 5b | 已確認 Activity 版沿用 ActionCable（見 R-3） |
| rubocop todo 基準凍結後就永遠不修 | Phase 0 | 每個 Phase 順手清掉當階段碰到的檔案 |

---

## 建議節奏

Phase 0 和 Phase 1 建議一起排，做完就有一個「能跑完一局含 AI 對局、且有測試網」的基準點——
從那裡開始升級，每一步出問題都能立刻知道是哪一步造成的。

Phase 2–5 的升級本身多半是機械性的，真正花時間的是 Phase 0 的測試補齊（見上方基準線——目前全套只有 32 個 `expect`）。
