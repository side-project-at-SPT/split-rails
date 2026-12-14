# 開發環境

本機不裝 Ruby：`bundle`、`bin/rails`、`rspec` 一律在 docker compose 的 container 裡跑。
compose 起兩個 service：

| service | 內容 | 對外 port |
|---|---|---|
| `app` | Rails（Puma，Solid Queue 以 plugin 跑在裡面） | 3000 |
| `db` | PostgreSQL 14 | 25433（避開本機已佔用的 5432／25432） |

下面的指令都假設先定義了：

```bash
dc() { docker compose -f docker-compose.dev.yml "$@"; }
```

## 第一次

```bash
dc run --rm app bin/rails db:prepare                     # development 資料庫
dc run --rm -e RAILS_ENV=test app bin/rails db:prepare   # test 資料庫
```

`dc up` 不會自動跑 `db:prepare`，拉到新的 migration 之後也要再跑一次 `db:migrate`。

## 日常

```bash
dc up                                                    # http://localhost:3000，/up 回 200 表示正常
dc run --rm -e RAILS_ENV=test app bundle exec rspec      # 測試（一定要帶 RAILS_ENV=test，見下方）
dc run --rm app bundle exec rubocop                      # lint，CI 會擋
dc run --rm app bundle exec brakeman -q                  # 安全掃描，CI 會擋
dc exec app bin/rails console
dc run --rm app bin/rails db:migrate
dc restart app                                           # 新增 job class 之後要重啟，見下方
dc down                                                  # 停掉，資料保留
dc down -v                                               # 連資料庫和 gem 的 volume 一起清掉
```

## 要注意的地方

- **跑測試一定要帶 `-e RAILS_ENV=test`**：compose 把 `RAILS_ENV` 設成 `development`，
  `rails_helper` 只在沒設定時才用 `test`，不帶的話測試會跑在 development 資料庫上。
- **gem 裝在 named volume `bundle`**：`bundle install`／`update` 不用重建 image；
  只有換 Ruby 版本時要清掉這個 volume 再 build（`Dockerfile.dev` 的 `RUBY_VERSION` 與 `.ruby-version` 一起改）。
- **背景 job 跑在 Puma 裡**：開局倒數（`GameStartCountdownJob`）和 AI 走棋（`AiMoveJob`）都是 Solid Queue 的 job。
  新增 job class 之後要 `dc restart app`，否則 worker 找不到新的 class。
- **Rack::Attack 在 dev 是開的**（`ENABLE_RACK_ATTACK=true`）：用腳本連續打 API 會收到 429，重啟 app 就會清掉計數。
- 前端在另一個 repo：<https://github.com/side-project-at-SPT/split-front>
