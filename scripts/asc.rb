# Minimal App Store Connect API client. Stops with Apple's own message on any error; never prints the key.
require "openssl"; require "json"; require "base64"; require "net/http"

module ASC
  def self.token
    key = begin
      OpenSSL::PKey.read(ENV.fetch("ASC_KEY_P8").delete("\r").sub(/\A[^-]*/, "").strip + "\n")
    rescue OpenSSL::PKey::PKeyError
      abort "ASC_KEY_P8 is empty or not a private key"
    end
    b64 = ->(s) { Base64.urlsafe_encode64(s, padding: false) }
    now = Time.now.to_i
    input = [{ alg: "ES256", kid: ENV["ASC_KEY_ID"], typ: "JWT" },
             { iss: ENV["ASC_ISSUER_ID"], iat: now, exp: now + 600, aud: "appstoreconnect-v1" }].map { |h| b64.(h.to_json) }.join(".")
    sig = OpenSSL::ASN1.decode(key.sign("SHA256", input)).value.map { |i| i.value.to_s(2).rjust(32, "\0") }.join
    "#{input}.#{b64.(sig)}"
  end

  def self.call(path, body = nil, allow: [])
    @token ||= token
    uri = URI("https://api.appstoreconnect.apple.com/v1/#{path.gsub("[", "%5B").gsub("]", "%5D")}")
    req = (body ? Net::HTTP::Post : Net::HTTP::Get).new(uri, "Authorization" => "Bearer #{@token}", "Content-Type" => "application/json")
    req.body = body.to_json if body
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |h| h.request(req) }
    json = res.body.to_s.empty? ? {} : JSON.parse(res.body)
    abort "#{path.split("?").first}: " + json["errors"].map { |e| "#{e["code"]}: #{e["detail"]}" }.join("; ") if json["errors"] && !allow.include?(res.code)
    json
  end
end
