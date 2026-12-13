json.id user.id
json.nickname user.preferences&.dig('nickname') || 'none'
json.is_online user.lobby_presence.present?
json.room_id user.room_id
json.role user.role
