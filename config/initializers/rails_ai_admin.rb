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
