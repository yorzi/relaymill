# frozen_string_literal: true

# The first sample is identical on both requests. Only a later recipient
# has different personalization, with the same identity and address.
module ApprovalComparison
  def self.seed(workspace, author)
    sender = workspace.configure_ses!(region: "eu-west-1", from_address: "news@example.test",
      access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(20))
    segment = workspace.segments.create!(name: "Readers", predicate: { "op" => "AND",
      "rules" => [ { "field" => "contacts.locale", "operator" => "eq", "value" => "en" } ] })
    draft = workspace.broadcasts.create!(name: "River notes", topic: "news", channel_type: "email",
      subject: "Winter letter", body_markdown: "Welcome {{ contact.name }}.", email_format: "studio_letter",
      segment: segment, channel_account: sender)
    readers = 51.times.map do |i|
      contact = workspace.contacts.create!(name: "Reader #{i + 1}", locale: "en", email: "reader#{i + 1}@example.test")
      channel = contact.channel_identities.sole
      channel.update!(subscribed: true)
      channel.marketing_permissions.create!(recorded_by: author, granted_at: 1.day.ago, address_version: channel.address_version,
        topic: "news", source: "Synthetic signup")
      contact
    end
    previous = BroadcastApproval.submit!(draft, author)
    raise unless previous.decide!(author, "approved") == :ok

    readers.last.update!(name: "Edited Reader")
    current = BroadcastApproval.submit!(draft, author)
    raise unless current.snapshot == previous.snapshot && current.id != previous.id

    [ previous.reload, current ]
  end
end
