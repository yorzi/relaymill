module SignedNotification
  Signer = Data.define(:url, :pem, :key)

  private

  def with_certificate(count: 1, valid_for: 5.minutes)
    original = ENV["SSL_CERT_FILE"]
    signers = (1..count).map { |serial| synthetic_signer(serial, valid_for) }
    @signer = signers.first
    @settings[:signing_certificates] = signers.to_h { |signer| [ signer.url, signer.pem ] }
    Tempfile.create("synthetic-trust") do |file|
      signers.each { |signer| file.write(signer.pem) }
      file.flush
      ENV["SSL_CERT_FILE"] = file.path
      yield(*signers)
    end
  ensure
    ENV["SSL_CERT_FILE"] = original
    @signer = nil
  end

  def synthetic_signer(serial, valid_for)
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = serial
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/OU=fixture#{serial}/CN=sns.eu-west-1.amazonaws.com")
    cert.public_key = key.public_key
    cert.not_before = Time.current - 5.minutes
    cert.not_after = Time.current + valid_for
    cert.sign(key, OpenSSL::Digest::SHA256.new)
    url = "https://sns.eu-west-1.amazonaws.com/SimpleNotificationService-local#{serial}.pem"
    Signer.new(url, cert.to_pem, key)
  end

  def receipt(type)
    { "eventType" => type, "mail" => { "sendingAccountId" => "123456789012", "source" => @account.from_address,
      "destination" => [ @identity.address ], "messageId" => "msg-1", "tags" => { "relaymill_attempt" => [ @attempt.reference ] } },
      "delivery" => { "recipients" => [ @identity.address ] },
      "complaint" => { "complainedRecipients" => [ { "emailAddress" => @identity.address } ] },
      "bounce" => { "bounceType" => "Permanent", "bouncedRecipients" => [ { "emailAddress" => @identity.address } ] } }
  end

  def post_notification(event, id: SecureRandom.uuid, account: @account, signer: @signer)
    body = { "Message" => event.to_json, "MessageId" => id, "Timestamp" => Time.current.iso8601,
      "TopicArn" => @settings[:topic_arn], "Type" => "Notification" }
    signed = body.flatten.join("\n") + "\n"
    body.merge!("SignatureVersion" => "2", "SigningCertURL" => signer.url,
      "Signature" => Base64.strict_encode64(signer.key.sign("SHA256", signed)))
    yield body if block_given?
    post "/ses/notifications/#{account.id}", params: body.to_json, headers: { "Content-Type" => "text/plain" }
  end
end
