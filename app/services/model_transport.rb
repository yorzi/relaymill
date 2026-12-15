require "faraday"
require "faraday/net_http"
require "ipaddr"
require "socket"

# The adapter may be shared across workspaces. Resolve and pin each request
# independently, leaving the provider name intact for TLS and the Host header.
class ModelTransport < Faraday::Adapter::NetHttp
  class OpenAI < ModelTransport
    HOST = "api.openai.com"
    COMPLETION = "/v1/chat/completions"
  end

  class Anthropic < ModelTransport
    HOST = "api.anthropic.com"
    COMPLETION = "/v1/messages"
  end

  def build_connection(env)
    super.tap do |http|
      http.use_ssl = true
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.verify_hostname = true
    end
  end

  def net_http_connection(env)
    url = env[:url]
    host = self.class::HOST
    unless url.scheme == "https" && url.hostname == host && url.port == 443 &&
        !url.userinfo && !url.query && !url.fragment && permitted_path?(env[:method], url.path)
      raise Faraday::ConnectionFailed, "Unexpected model destination"
    end

    answers = resolve(host)
    unless answers.any? && answers.all? { |ip| RelayMill::PublicAddress.allowed?(IPAddr.new(ip)) }
      raise Faraday::ConnectionFailed, "Unavailable model destination"
    end

    # Disable proxy discovery and prevent a second DNS lookup at connect time.
    Net::HTTP.new(host, 443, nil).tap { |http| http.ipaddr = answers.first }
  rescue SocketError, SystemCallError, Timeout::Error, IPAddr::Error
    raise Faraday::ConnectionFailed, "Model name resolution failed"
  end

  private

  def permitted_path?(method, path)
    case method
    when :get
      path.start_with?("/v1/models/") && LlmSetting::MODEL_ID.match?(path.delete_prefix("/v1/models/"))
    when :post
      path == self.class::COMPLETION
    end
  end

  def resolve(host)
    Addrinfo.getaddrinfo("#{host}.", 443, :UNSPEC, :STREAM, Socket::IPPROTO_TCP, 0, timeout: 5).map(&:ip_address)
  end
end
