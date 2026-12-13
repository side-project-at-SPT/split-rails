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
