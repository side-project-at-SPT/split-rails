# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_13_092028) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "bots", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "visitor_id", null: false
    t.string "webhook_url", null: false
    t.integer "concurrent_number", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", default: "offline", null: false
    t.index ["visitor_id"], name: "index_bots_on_visitor_id"
  end

  create_table "game_steps", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.integer "step_number", null: false
    t.integer "step_type", null: false
    t.integer "current_player_index", null: false
    t.json "pastures", default: []
    t.integer "game_phase", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "action", default: {}
    t.index ["game_id"], name: "index_game_steps_on_game_id"
  end

  create_table "games", force: :cascade do |t|
    t.bigint "room_id"
    t.boolean "is_finished", default: false
    t.json "players", default: []
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "current_player_index", default: 0
    t.index ["room_id"], name: "index_games_on_room_id"
  end

  create_table "lobby_presences", force: :cascade do |t|
    t.bigint "visitor_id", null: false
    t.datetime "created_at", null: false
    t.index ["visitor_id"], name: "index_lobby_presences_on_visitor_id", unique: true
  end

  create_table "player_presences", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "player_id", null: false
    t.datetime "connected_at", null: false
    t.index ["game_id", "player_id"], name: "index_player_presences_on_game_id_and_player_id", unique: true
    t.index ["game_id"], name: "index_player_presences_on_game_id"
  end

  create_table "rooms", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "closed_at"
    t.integer "owner_id"
    t.datetime "game_starts_at"
    t.boolean "game_start_interrupted", default: false, null: false
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "visitors", force: :cascade do |t|
    t.string "name"
    t.string "password_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "preferences"
    t.integer "role", default: 2, null: false
    t.bigint "bot_id"
    t.index ["bot_id"], name: "index_visitors_on_bot_id"
  end

  create_table "visitors_rooms", force: :cascade do |t|
    t.bigint "visitor_id", null: false
    t.bigint "room_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "ready", default: false
    t.string "character", default: "none"
    t.index ["room_id"], name: "index_visitors_rooms_on_room_id"
    t.index ["visitor_id"], name: "index_visitors_rooms_on_visitor_id"
  end

  add_foreign_key "bots", "visitors"
  add_foreign_key "game_steps", "games"
  add_foreign_key "lobby_presences", "visitors", on_delete: :cascade
  add_foreign_key "player_presences", "games", on_delete: :cascade
  add_foreign_key "player_presences", "visitors", column: "player_id", on_delete: :cascade
  add_foreign_key "visitors", "bots"
  add_foreign_key "visitors_rooms", "rooms"
  add_foreign_key "visitors_rooms", "visitors"
end
