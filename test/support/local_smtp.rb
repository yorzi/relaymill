require "net/smtp"
require "open3"
require "socket"
require "openssl"

# WebMock only intercepts HTTP. An unexpected call outside the fixture must
# never reach the public address used to exercise configuration validation.
Net::SMTP.prepend(Module.new do
  def tcp_socket(*)
    raise "Unexpected SMTP socket"
  end
end)

# One synthetic server, one connection. Replace only the test client's socket
# destination and trust store. The actual TLS negotiation and SMTP codec run.
class LocalSmtp
  attr_reader :recipient, :sender, :message, :authenticated, :connections

  def initialize(config, reply: :accept, quit: :normal)
    @config = config
    @reply = reply
    @quit = quit
    @connections = 0
    @context = OpenSSL::SSL::SSLContext.new
    @context.key = OpenSSL::PKey::EC.generate("prime256v1")
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=smtp.example.test")
    cert.public_key = @context.key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 600
    cert.add_extension(OpenSSL::X509::ExtensionFactory.new.create_extension("subjectAltName", "DNS:smtp.example.test"))
    cert.sign(@context.key, OpenSSL::Digest::SHA256.new)
    @context.cert = cert
    @store = OpenSSL::X509::Store.new.add_cert(cert)
  end

  def run
    server = TCPServer.new("127.0.0.1", 0)
    client = Net::SMTP.method(:new)
    fixture = self
    Net::SMTP.define_singleton_method(:new) do |address, port, **options|
      fixture.client_for(client, server, address, port, options)
    end
    worker = Thread.new { serve(server) }
    yield
    raise "SMTP fixture did not finish" unless worker.join(4)

    self
  ensure
    Net::SMTP.singleton_class.remove_method(:new) if client
    worker&.kill&.join
    server&.close
  end

  # Only the synthetic relay has the original DATA bytes. Keep these off disk
  # and out of assertion messages, including on a failed qualification.
  def check_one_click!(kind)
    checker = File.expand_path("../../tools/verify-message/check-smtp.mjs", __dir__)
    output, error, status = Open3.capture3("node", checker, kind, stdin_data: message, binmode: true)
    raise "Unexpected offline SMTP qualification result" unless status.success? && error.empty? && output == "PASS #{kind}\n"

    true
  end

  def client_for(client, server, address, port, options)
    @connections += 1
    raise "Unexpected SMTP connection" unless @connections == 1 && address == @config[:ipv4] && port == @config[:port]
    raise "Unexpected SMTP hostname" unless options[:tls_hostname] == @config[:host]

    smtp = client.call(address, port, **options, ssl_context_params: options.fetch(:ssl_context_params).merge(cert_store: @store))
    short_timeout = @reply == :timeout
    smtp.define_singleton_method(:tcp_socket) do |*, **|
      self.read_timeout = 0.5 if short_timeout
      TCPSocket.new("127.0.0.1", server.addr[1])
    end
    smtp
  end

  private

  def serve(server)
    socket = server.accept
    if @config.fetch(:port) == 587
      socket.write("220 smtp.example.test\r\n")
      expect(socket, "EHLO ")
      if @reply == :no_starttls
        socket.write("250 AUTH PLAIN\r\n")
        raise "Unexpected plaintext submission" if socket.gets
        return
      end

      socket.write("250-smtp.example.test\r\n250 STARTTLS\r\n")
      expect(socket, "STARTTLS")
      socket.write("220 Ready\r\n")
    end
    tls = OpenSSL::SSL::SSLSocket.new(socket, @context)
    tls.accept
    tls.write("220 smtp.example.test\r\n") if @config.fetch(:port) == 465
    expect(tls, "EHLO ")
    tls.write("250-smtp.example.test\r\n250 AUTH PLAIN\r\n")
    auth = expect(tls, "AUTH PLAIN ")
    raise "Wrong test identity" unless auth == Base64.strict_encode64("\0#{@config[:username]}\0#{@config[:password]}")

    @authenticated = true
    tls.write("235 OK\r\n")
    @sender = expect(tls, "MAIL FROM:")
    tls.write("250 OK\r\n")
    @recipient = expect(tls, "RCPT TO:")
    tls.write("250 OK\r\n")
    expect(tls, "DATA")
    tls.write("354 Send message\r\n")
    @message = +""
    while (line = tls.gets) && line != ".\r\n"
      @message << line.sub(/\A\.\./, ".")
    end
    return if @reply == :drop
    return tls.gets if @reply == :timeout

    replies = { reject: "550 Refused\r\n", temporary: "451 Please try later\r\n", unexpected: "399 Unexpected\r\n" }
    tls.write(replies.fetch(@reply, "250 Accepted\r\n"))
    return if @reply == :quit_drop
    if @quit == :normal
      tls.write("221 Bye\r\n") if tls.gets == "QUIT\r\n"
      return
    end

    expect(tls, "QUIT")
    return if @quit == :disconnect

    raise "Unexpected closing response" unless @quit == :temporary
    tls.write("451 Closing failure\r\n")
  rescue OpenSSL::SSL::SSLError
    raise unless @reply == :wrong_host
  ensure
    tls&.close
    socket&.close
  end

  def expect(socket, prefix)
    line = socket.gets
    raise "Expected #{prefix}" unless line&.start_with?(prefix)

    line.chomp.delete_prefix(prefix)
  end
end
