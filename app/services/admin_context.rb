# The S0 browser qualification provisions a disposable operator in test only.
# S1 will supply the application's persistent membership-based context.
class AdminContext
  Operator = Data.define(:id)
  Workspace = Data.define(:id)

  def self.test_token
    ENV["RELAYMILL_S0_OPERATOR_TOKEN"].presence if Rails.env.test?
  end

  def resolve(controller)
    token = self.class.test_token
    return unless token && controller.session[:operator_version] == Digest::SHA256.hexdigest(token)

    RailsAiAdmin::Context.new(actor: Operator.new("s0"), tenant: Workspace.new("s0"), security_version: "1")
  end
end
