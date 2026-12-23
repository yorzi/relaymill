require "webmock"
require_relative "sequence_fixture"

# Only the browser test process can reach these checkpoints over its private pipe.
# Only the sender profile needs a fixture. Membership and approval rights use the UI.
class FirstBroadcast
  include SequenceFixture

  def initialize
    raise unless Rails.env.test? && User.none? && Workspace.none?

    WebMock.enable!
    WebMock.disable_net_connect!
    ENV.delete("REGISTRATION_OPEN")
    ENV["INVITE_CODES"] = SecureRandom.hex(24)
    @bootstrap = InstanceBootstrap.issue!
    @send = WebMock.stub_request(:post, "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails").with do |request|
      mail = JSON.parse(request.body)
      message = mail.dig("Content", "Simple")
      mail["Destination"] == { "ToAddresses" => [ "reader@example.test" ] } &&
        message.dig("Body", "Text", "Data").include?("Hello Rowan!") &&
        message.fetch("Headers").map { |field| field["Name"] } == %w[List-Unsubscribe List-Unsubscribe-Post]
    end.to_return do |request|
      header = JSON.parse(request.body).dig("Content", "Simple", "Headers").first.fetch("Value")
      url = URI(header[1...-1])
      raise "Unexpected unsubscribe origin" unless url.host == "studio.example.test" && url.path == "/unsubscribe"

      @withdrawal = url.request_uri
      { body: { MessageId: "trial-response" }.to_json }
    end
  end

  def run(origin, browser)
    IO.popen({ "RELAYMILL_BROWSER_ORIGIN" => origin }, browser, "r+") do |pipe|
      pipe.sync = true
      pipe.puts JSON.generate(token: @bootstrap, invitation: ENV.fetch("INVITE_CODES"))
      checkpoint(pipe, "channel") { configure_channel }
      checkpoint(pipe, "reviewer") { verify_viewer }
      checkpoint(pipe, "cancel") do
        approval = BroadcastApproval.sole
        raise unless @workspace.memberships.where(approver: true).pluck(:user_id, :role) == [ [ @reviewer.id, "viewer" ] ]
        raise unless approval.status == "approved" && approval.schedule_state.nil? && Delivery.none? && DeliveryAttempt.none?
        WebMock.assert_not_requested(@send)
      end
      checkpoint(pipe, "schedule") do
        approval = BroadcastApproval.sole
        raise unless approval.scheduled_by_id == @operator.id && approval.submitted_by_id == @operator.id &&
          approval.decided_by_id == @reviewer.id && approval.schedule_state == "scheduled"

        DispatchScheduledBroadcastsJob.set(queue: "first_trial").perform_later
      end
      checkpoint(pipe, "submit") { SubmitMarketingDeliveriesJob.set(queue: "first_trial").perform_later }
      checkpoint(pipe, "receipt") do
        attempt = DeliveryAttempt.sole
        raise unless attempt.outcome == "provider_accepted" && DeliveryReceipt.none?

        notification = SecureRandom.uuid
        timestamp = Time.current
        2.times { record_event(attempt, time: timestamp, notification: notification) }
        raise unless DeliveryReceipt.count == 1 && @withdrawal
      end
      pipe.puts @withdrawal
    end
    return false unless $?.success?

    WebMock.assert_requested(@send, times: 1)
    raise unless Contact.count == 1 && MarketingPermission.count == 1 && Delivery.count == 1 &&
      DeliveryAttempt.sole.unsubscribed_at && ContactTopicOptOut.count == 1 && EngagementEvent.none?

    puts "PASS operator granted and removed their own approval rights and granted the viewer approval rights by keyboard"
    puts "PASS bilingual recipient review, cancel before scheduling and keyboard confirmation"
    puts "PASS fresh bootstrap, invited reviewer, explicit membership and approval, one intercepted SES request, one deduplicated receipt and one attributed opt-out"
    true
  end

  private

  def checkpoint(pipe, name)
    raise "Browser did not reach #{name}" unless pipe.gets&.chomp == name

    yield
    pipe.puts "ok"
  end

  def configure_channel
    @workspace = Workspace.sole
    @operator = User.sole
    raise unless @operator.instance_operator? && !Membership.sole.approver?

    @account = @workspace.channel_accounts.sole
    Rails.application.config.x.ses_marketing = { "channel_#{@account.id}": {
      enabled: true, workspace_id: @workspace.id, from_address: @account.from_address, region: @account.region,
      postal_address: "45 River Lane, Bay City", public_origin: "https://studio.example.test",
      channel_revision: @account.updated_at.utc.iso8601(6), dkim_headers_verified: true, postal_address_verified: true,
      topic_arn: "arn:aws:sns:eu-west-1:123456789012:studio", configuration_set: "studio"
    } }
  end

  def verify_viewer
    @reviewer = User.find_by!(email_address: "reviewer@example.test")
    raise unless @reviewer.memberships.sole.role == "viewer" && !@reviewer.instance_operator? &&
      BroadcastApproval.sole.status == "pending" && Delivery.none?

    raise "Unexpected account languages" unless @reviewer.locale == "zh-CN" && @operator.reload.locale == "en"
    raise unless @reviewer.memberships.sole.workspace == @workspace && WorkspaceInvitation.sole.used_at
    raise unless RailsAiAdmin::AuditEvent.where(resource_key: "workspace_invitations").order(:id).pluck(:code) ==
      %w[INVITATION_ISSUED INVITATION_REDEEMED]
    raise if @workspace.memberships.exists?(approver: true)
  end
end
