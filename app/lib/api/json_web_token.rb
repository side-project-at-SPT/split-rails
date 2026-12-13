module Api
  class JsonWebToken
    BASE_ISSUER = ENV.fetch('ZEABUR_WEB_URL') { 'http://localhost:3000/' }
    JWT_EXPIRATION = ENV.fetch('JWT_EXPIRATION') { 1.hours.to_i }

    class << self
      def encode(payload, exp = JWT_EXPIRATION.seconds.from_now)
        payload[:exp] = exp.to_i
        payload[:iss] = BASE_ISSUER
        JWT.encode(payload, ENV.fetch('JWT_SECRET') { 'secret' })
      end

      # 只認自己簽發的 token；其他 issuer（原本的 GaaS Auth0）回傳 nil
      def decode(token)
        payload, _header = JWT.decode(token, nil, false)
        return unless payload['iss'] == BASE_ISSUER

        body = JWT.decode(token, ENV.fetch('JWT_SECRET') { 'secret' })[0]
        HashWithIndifferentAccess.new body
      end
    end
  end
end
