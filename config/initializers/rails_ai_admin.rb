RailsAiAdmin.configure do |config|
  config.title = "RelayMill Administration"
  config.context_adapter = "AdminContext"
  config.authorization_adapter = "AdminPolicyAdapter"
  config.resources = %w[
    WorkspaceAdmin ContactAdmin ChannelIdentityAdmin BroadcastAdmin DeliveryAdmin
    SuppressionAdmin AddressSuppressionAdmin BroadcastApprovalAdmin
  ]
  config.authentication_path = "/session/new"
end

# The engine also accepts a synchronous CSV write mode. All contact file writes
# must go through the reviewed draft and its digest-bound confirmation instead.
Rails.application.config.to_prepare do
  RailsAiAdmin::ImportsController.prepend(ContactImportUpload) unless RailsAiAdmin::ImportsController < ContactImportUpload
end
