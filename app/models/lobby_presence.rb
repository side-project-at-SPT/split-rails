# 大廳線上名單：訂閱 LobbyChannel 期間有一筆
class LobbyPresence < ApplicationRecord
  belongs_to :visitor

  class << self
    def add(visitor) = upsert({ visitor_id: visitor.id, created_at: Time.current }, unique_by: :visitor_id)
    def remove(visitor) = where(visitor_id: visitor.id).delete_all
    def online?(visitor_id) = exists?(visitor_id:)
  end
end
