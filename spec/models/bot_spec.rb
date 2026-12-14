require 'rails_helper'
require 'socket'

RSpec.describe Bot, type: :model do
  # 回傳值目前沒用上（Phase 8 才接上），所以 webhook 出任何錯都只能回傳 nil，
  # 不能拋到 AI 那一手讓對局停住（#23）
  describe '#generate_grid_to_place_stack' do
    let(:owner) { Visitor.new_visitor }

    def bot_with(webhook_url) = described_class.create!(name: 'jev', owner:, webhook_url:)

    # 在本機開一個只回應一次的 HTTP server，測真的 HTTPX 行為，不用 double
    def serve_once(status:, content_type:, body:)
      server = TCPServer.new('127.0.0.1', 0)
      Thread.new do
        client = server.accept
        while (line = client.gets) && line != "\r\n"; end
        client.write("HTTP/1.1 #{status}\r\nContent-Type: #{content_type}\r\n" \
                     "Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
        client.close
      ensure
        server.close
      end
      "http://127.0.0.1:#{server.addr[1]}/decide"
    end

    it '回傳 webhook 給的 JSON' do
      url = serve_once(status: '200 OK', content_type: 'application/json', body: '{"x":1,"y":2}')

      expect(bot_with(url).generate_grid_to_place_stack({})).to eq('x' => 1, 'y' => 2)
    end

    it '沒設定 webhook 就不發請求（原本會改打 https://ipinfo.io）' do
      allow(HTTPX).to receive(:with).and_call_original

      expect(bot_with('').generate_grid_to_place_stack({})).to be_nil
      expect(HTTPX).not_to have_received(:with)
    end

    it '回傳的不是 JSON 時回傳 nil，不拋錯' do
      url = serve_once(status: '200 OK', content_type: 'text/html', body: '<html>up</html>')

      expect(bot_with(url).generate_grid_to_place_stack({})).to be_nil
    end

    it '回傳 5xx 時回傳 nil，不拋錯' do
      url = serve_once(status: '500 Internal Server Error', content_type: 'application/json', body: '{}')

      expect(bot_with(url).generate_grid_to_place_stack({})).to be_nil
    end

    it '連不上時回傳 nil，不拋錯' do
      port = TCPServer.new('127.0.0.1', 0).then { |s| s.addr[1].tap { s.close } }

      expect(bot_with("http://127.0.0.1:#{port}/decide").generate_grid_to_place_stack({})).to be_nil
    end
  end
end
