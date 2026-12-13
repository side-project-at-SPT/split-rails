# BACKLOG

想到但還沒排進計畫的事，記下為什麼要做。要做的時候再搬進 `docs/migration-plan.md` 或開 issue。

## 觀察 Rack::Attack 有沒有擋到人（2026-12-13）

**為什麼：** `ae07f8c` 把限流（每個 IP 每 5 分鐘 100 次）與登入封鎖改對之後，API 第一次真的會被擋，
但現在被擋了不會留下任何紀錄：

- 沒有程式訂閱 `throttle.rack_attack`／`blocklist.rack_attack` 事件
- `Rails::Rack::Logger` 排在 `Rack::Attack` 前面，被擋的請求只留一行 `Started ...`，沒有 `Completed 429`
- 前端 axios 攔截器只處理 401，429 只會顯示預設的 `Retry later`

多人從同一個對外 IP 進來（同一個 Wi-Fi、Discord Activity）時比較可能撞到上限，沒有紀錄就無從判斷該不該調整。

**可以做的（依建議順序）：**

1. initializer 訂閱上面兩個事件，寫一行 warn log（規則名稱、IP、路徑、限流或封鎖），Dokploy log 搜 `rack_attack`
2. 前端把 429 當成獨立情況，顯示「操作太頻繁，請稍後再試」
3. 前面有 Cloudflare 的話，用它的 Analytics 依狀態碼篩 429（不用改程式，但看不出規則與路徑）
4. 長期：被擋次數做成 metrics counter，接 vendor-neutral 的觀測管線

**順手：** `config/application.rb` 的 `config.middleware.use Rack::Attack` 是多餘的——rack-attack 6
會自動掛進 middleware，`bin/rails middleware` 裡因此出現兩次（內部有防重複，不會重複計數）。

**注意：** dev 預設 cache 是 `null_store`，限流不會累積；本機要實測得先 `bin/rails dev:cache`。

## 前端只套用比較新的盤面（2026-12-13）

**為什麼：** ActionCable 把每則訊息丟進 worker pool 的多條執行緒送出，**抵達順序不保證等於廣播順序**。
Phase 5b R-3 換成 Solid Cable 後更常發生：每 0.1 秒輪詢一次，連續廣播的幾則常在同一次輪詢一起讀出、同時送出。

R-3 驗收時量過（兩位玩家下完一局，Solid Cable 11 局／Redis 7 局）：

| | Solid Cable | Redis |
|---|---|---|
| 兩位玩家收到的事件順序不同 | 11 局都有 | 0 局 |
| `stack_splitted` 與 `turn_started` 對調 | 常見 | 沒看到 |
| `game_over` 比最後一手的 `stack_splitted` 先到 | 4 局 | 沒看到 |
| 落子事件的盤面 `step` 倒退 | 0 次 | 0 次 |

目前對前端的影響不大：`turn_started` 前端沒處理；`game_over` 只設旗標，最後的盤面晚幾毫秒到仍會套用。
真正的風險是**兩個落子事件對調**：前端（`GameView.vue`）收到 `stack_placed`／`stack_splitted` 就整份蓋掉盤面，
舊盤面晚到會把畫面蓋回去，直到下一個事件。真人下棋兩手間隔數秒不太會撞到，
但 AI 連續走棋時好幾手在幾毫秒內廣播，就可能發生。

**可以做的：** split-front 的 `GameView.vue` 只在 `data.game_data.step` 比目前大時才套用。
後端不改：要保證順序得把 ActionCable 的 worker pool 縮成一條執行緒，但 `RoomChannel#ready` 的倒數會佔住它 5 秒（S-4a）。
