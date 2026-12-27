# Synthetic historical records only. Do not run a scheduler or call a sender.
module ReviewHistory
  def seed_history(workspace, user)
    @account = workspace.configure_ses!(region: "eu-west-1", from_address: "reporter@example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    @readers = 9.times.map do |index|
      contact = workspace.contacts.create!(email: "reader-#{index}@example.test", name: "Private reader #{index}")
      identity = contact.channel_identities.sole
      identity.update!(subscribed: true)
      permission = identity.marketing_permissions.create!(address_version: 1, topic: "internal", source: "Synthetic signup",
        recorded_by: user, granted_at: 80.days.ago)
      TrackingConsent.create!(marketing_permission: permission, granted_at: 79.days.ago, source: "Synthetic tracking",
        recorded_by: user, retain_until: 30.days.from_now)
      identity
    end
    @older = archive(workspace, user, "January dispatch", 31.days.ago, %w[delivered provider_accepted failed])
    archive(workspace, user, "Spring dates", 12.days.ago, %w[delivered delivered delivered delivered], tracking: true)
    archive(workspace, user, "Workshop notes", 7.days.ago, %w[provider_accepted provider_accepted preparation_failed], smtp: true)
    @issue = archive(workspace, user, "Studio newsletter", 1.day.ago,
      %w[delivered delivered bounced failed provider_accepted unknown complained suppressed preparation_failed], tracking: true)
    delivered = @issue.deliveries.where(status: "delivered").order(:id).first.delivery_attempt
    delivered.update!(unsubscribed_at: 2.hours.ago)
    grant = TrackingConsent.find_by!(marketing_permission: @readers.first.marketing_permissions.sole)
    link = BroadcastLink.register(@issue, "https://reader.example.test/private-path?edition=7")
    fields = { tracking_consent: grant, delivery_attempt: delivered, occurred_at: 3.hours.ago }
    OpenEvent.create!(**fields, automated: true)
    ClickEvent.create!(**fields, automated: false, broadcast_link: link)
    ClickEvent.create!(**fields, automated: true, broadcast_link: link)
  end

  def archive(workspace, user, name, time, statuses, smtp: false, tracking: false)
    broadcast = workspace.broadcasts.create!(name: name, topic: "internal", subject: "Private subject",
      body_markdown: "Private body", channel_type: "email", channel_account: @account)
    snapshot = @readers.first(statuses.size).map { |identity| [ identity.contact_id.to_s, identity.id.to_s, "1" ] }
    intent = { "marketing" => {} }
    if tracking
      intent = { "template_id" => "studio_letter", "marketing" => { "track_engagement" => true } }
    end
    approval = broadcast.broadcast_approvals.create!(status: "approved", submitted_by: user, decided_by: user,
      decided_at: time, scheduled_by_id: user.id, schedule_state: "sending", snapshot: snapshot, intent: intent,
      intent_digest: Broadcasts::Intent.digest(intent), sender: { "provider" => smtp ? "smtp" : "aws_ses" })
    statuses.each_with_index do |status, index|
      identity = @readers.fetch(index)
      # A preparation error is recorded as failed without a corresponding attempt.
      result = status == "preparation_failed" ? "failed" : status
      delivery = broadcast.deliveries.create!(broadcast_approval: approval, workspace_id: workspace.id, channel_type: "email",
        channel_account_id: @account.id, contact_id: identity.contact_id, channel_identity_id: identity.id,
        address_version: 1, marketing: true, status: result, suppression_reason: ("unsubscribed" if status == "suppressed"))
      next if %w[claiming suppressed preparation_failed].include?(status)

      accepted = !%w[unknown failed].include?(status)
      attempt = delivery.delivery_attempts.create!(reference: SecureRandom.uuid, address_digest: identity.address_digest,
        topic_arn: smtp ? "" : "synthetic", started_at: time, responded_at: (time if status != "unknown"),
        provider_message_id: (SecureRandom.uuid if accepted && !smtp), outcome: accepted ? "provider_accepted" : status)
      if %w[delivered bounced complained].include?(status)
        attempt.delivery_receipts.create!(notification_id: SecureRandom.uuid, event: status, received_at: time + 1.minute)
      end
    end
    broadcast
  end
end
