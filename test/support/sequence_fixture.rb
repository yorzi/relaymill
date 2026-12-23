module SequenceFixture
  def setup_audience(workspace, user)
    @workspace = workspace
    @user = user
    @account = workspace.configure_ses!(region: "eu-west-1", from_address: "letters@example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    @config = { enabled: true, workspace_id: workspace.id, from_address: @account.from_address, region: @account.region,
      postal_address: "45 River Lane, Bay City", public_origin: "https://studio.example.test",
      channel_revision: @account.updated_at.utc.iso8601(6), dkim_headers_verified: true, postal_address_verified: true,
      topic_arn: "arn:aws:sns:eu-west-1:123456789012:studio", configuration_set: "studio" }
    Rails.application.config.x.ses_marketing = { "channel_#{@account.id}".to_sym => @config }
    @readers = %w[alder linden maple].map do |name|
      identity = workspace.contacts.create!(email: "#{name}@example.test", name: name.capitalize).channel_identities.sole
      identity.update!(subscribed: true)
      %w[news welcome].each { |topic| permit_topic(identity, topic) }
      identity
    end
    @attempts = broadcast_to(@readers)
    @fields = { source_account_id: @account.id, source_topic: "news", starts_at: 1.day.ago, until_revoked: true,
      period_hours: 24, period_limit: 2 }
    @steps = [ { channel_account_id: @account.id, topic: "welcome", subject: "Your field guide",
      body_markdown: "Edition one for {{ contact.name }}.", email_format: "plain_text", offset_minutes: 5 },
      { channel_account_id: @account.id, topic: "welcome", subject: "Next chapter",
        body_markdown: "Edition two for {{ contact.name }}.", email_format: "studio_letter", offset_minutes: 60, expires_minutes: 120 } ]
  end

  def browser_outcomes
    version = SequenceVersion.submit!(@workspace.sequences.create!(name: "Field guide"), @user,
      attributes: @fields, steps: [ @steps.first.merge(offset_minutes: 0), @steps.second ])
    raise unless version.decide!(@user, "approved") == :ok
    @attempts.first(2).each { |attempt| raise unless record_event(attempt) }
    endpoint = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"
    WebMock.stub_request(:post, endpoint).to_timeout
    WebMock.stub_request(:post, endpoint).with do |request|
      JSON.parse(request.body).dig("Destination", "ToAddresses") == [ @readers.second.address ]
    end.to_return_json(status: 400, headers: { "x-amzn-errortype" => "MessageRejected" }, body: { message: "Refused" })
      .then.to_return_json(body: { MessageId: "retry-accepted" })
    DispatchSequenceStepsJob.perform_now
    raise unless version.enrollments.order(:id).map { |member| member.deliveries.sole.status } == %w[unknown failed]
    endpoint
  end

  def permit_topic(identity, topic)
    identity.marketing_permissions.create!(address_version: identity.address_version, topic: topic, granted_at: 1.day.ago,
      recorded_by: @user, source: "Fixture")
  end

  def broadcast_to(identities, topic: "news")
    broadcast = @workspace.broadcasts.create!(name: "Test", topic: topic, channel_type: "email", channel_account: @account,
      subject: "Test issue", body_markdown: "Field notes", scheduled_at: 1.minute.ago)
    identities.each { |identity| broadcast.add_recipient!(contact_id: identity.contact_id, identity_id: identity.id) }
    approval = BroadcastApproval.submit!(broadcast, @user)
    reviewer = @user
    if RelayMill::Reviews.separate_reviewer?(@workspace.id)
      unless @email_reviewer && @workspace.memberships.exists?(user: @email_reviewer, approver: true)
        @email_reviewer = User.create!(email_address: "review-#{SecureRandom.hex(8)}@example.test", password: SecureRandom.hex(16))
        @workspace.memberships.create!(user: @email_reviewer, role: "viewer", approver: true)
      end
      reviewer = @email_reviewer
    end
    raise unless approval.decide!(reviewer, "approved") == :ok
    schedule = Broadcasts::Schedule.new(approval)
    raise unless schedule.register!(@user) == :ok
    schedule.start_if_due!(Time.current)
    identities.map do |identity|
      target = broadcast.deliveries.find_by!(channel_identity_id: identity.id)
      attempt, = Broadcasts::SubmitDelivery.new(target).claim
      attempt.record_response!("provider_accepted", SecureRandom.uuid)
      attempt
    end
  end

  def record_event(attempt, time: Time.current, notification: SecureRandom.uuid, type: "Delivery", address: nil)
    address ||= ChannelIdentity.find(attempt.delivery.channel_identity_id).address
    mail = { "sendingAccountId" => "123456789012", "source" => @account.from_address,
      "destination" => [ address ], "messageId" => attempt.reload.provider_message_id }
    timestamp = time.respond_to?(:utc) ? time.utc.iso8601(6) : time
    event = { "eventType" => type, "mail" => mail, "delivery" => { "recipients" => [ address ], "timestamp" => timestamp },
      "complaint" => { "complainedRecipients" => [ { "emailAddress" => address } ] } }
    Ses::Receipt.new(@account, attempt.topic_arn, notification, event).record
  end
end
