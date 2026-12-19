# Synthetic history only. No jobs or provider calls.
module HeldBroadcasts
  def self.seed(workspace, user, count: 1)
    account = workspace.configure_ses!(region: "eu-west-1", from_address: "sender@example.test",
      access_key_id: SecureRandom.hex(10), secret_access_key: SecureRandom.hex(20))
    identities = 3.times.map do |index|
      workspace.contacts.create!(email: "reader-#{index}@example.test", name: "Private reader").channel_identities.sole
    end
    snapshot = identities.map { |identity| [ identity.contact_id.to_s, identity.id.to_s, "1" ] }
    intent = { "topic" => "trial", "subject" => "Private subject", "body_markdown" => "Private content",
      "marketing" => { "postal_address" => "Private office", "public_origin" => "https://studio.example.test" } }
    Array.new(count) do
      broadcast = workspace.broadcasts.create!(name: "Private issue", topic: "trial", channel_type: "email", channel_account: account)
      approval = broadcast.broadcast_approvals.create!(status: "approved", submitted_by: user, decided_by: user,
        decided_at: 1.day.ago, scheduled_by_id: user.id, schedule_state: "sending", snapshot: snapshot, intent: intent,
        intent_digest: Broadcasts::Intent.digest(intent), sender: { "provider" => "aws_ses", "from_address" => account.from_address })
      identities.each_with_index do |identity, index|
        delivery = broadcast.deliveries.create!(workspace_id: workspace.id, broadcast_approval: approval, channel_type: "email",
          channel_account_id: account.id, contact_id: identity.contact_id, channel_identity_id: identity.id, address_version: 1,
          marketing: true, status: index.zero? ? "claiming" : "unknown")
        next if index.zero?

        delivery.delivery_attempts.create!(reference: SecureRandom.uuid, address_digest: identity.address_digest,
          topic_arn: "synthetic", started_at: 1.hour.ago, outcome: "unknown")
      end
      approval
    end
  end
end
