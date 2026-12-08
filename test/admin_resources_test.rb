require_relative "../config/environment"
require "rails/test_help"

class AdminResourcesTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Alder studio")
    @other = Workspace.create!(name: "Birch studio")
    @password = SecureRandom.hex(18)
    @user = User.create!(email_address: "operator@example.test", password: @password)
    @member = @workspace.memberships.create!(user: @user, role: "admin")
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: @password, authenticity_token: csrf }
  end

  test "mounted admin requests redact search values from the logged URL" do
    get "/admin/contacts", params: { q: "synthetic-private-query" }
    assert_redirected_to "/admin/contacts"
    assert_equal "[FILTERED]", request.filtered_parameters.fetch("q")
    refute_includes request.filtered_path, "synthetic-private-query"
  end

  test "all declared resource pages scope rows, including requests through their broadcast" do
    local = populate(@workspace, "Alder")
    foreign = populate(@other, "Birch")
    local.each do |key, record|
      get "/admin/#{key}"
      assert_response :success
      assert_select "a[href='/admin/#{key}/#{record.id}']"
      assert_select "a[href='/admin/#{key}/#{foreign.fetch(key).id}']", count: 0
      get "/admin/#{key}/#{record.id}"
      assert_response :success
      refute_includes response.body, "alder@example.test"
      refute_includes response.body, "Private message"
      get "/admin/#{key}/#{foreign.fetch(key).id}"
      assert_response :not_found
    end
    @member.update!(role: "editor")
    get "/admin/contacts"
    assert_response :not_found
  end

  test "workspace rename is tenant-bound and records an audit event only after saving" do
    path = "/admin/workspaces/#{@workspace.id}"
    get "#{path}/edit"
    assert_response :success
    assert_equal "Alder studio", @workspace.reload.name
    assert_empty RailsAiAdmin::AuditEvent.all
    token = css_select("input[name=intent_ref]").sole["value"]
    patch path, params: { intent_ref: token, record: { name: "Alder workshops" }, authenticity_token: csrf }
    assert_response :see_other
    assert_equal "Alder workshops", @workspace.reload.name
    audit = RailsAiAdmin::AuditEvent.sole
    assert_equal [ "workspaces", "update", @workspace.id.to_s, "ui" ], [ audit.resource_key, audit.operation, audit.record_id, audit.origin ]
    assert_equal [ "name" ], audit.changed_fields
    assert_equal "raa:actor:User:#{@user.id}", audit.actor_ref
    assert_equal "raa:tenant:Workspace:#{@workspace.id}", audit.tenant_ref
    get "#{path}/history"
    assert_response :success
    assert_match(/Name/, response.body)
    get "/admin/workspaces/#{@other.id}/history"
    assert_response :not_found
    get "/admin/workspaces/#{@other.id}/edit"
    assert_response :not_found
    assert_equal "Birch studio", @other.reload.name
  end

  test "revoked administration cannot use an already opened edit form" do
    path = "/admin/workspaces/#{@workspace.id}"
    get "#{path}/edit"
    token = css_select("input[name=intent_ref]").sole["value"]
    @member.update!(role: "viewer")
    patch path, params: { intent_ref: token, record: { name: "Stale form" }, authenticity_token: csrf }
    assert_response :not_found
    assert_equal "Alder studio", @workspace.reload.name
  end

  test "consent, approval and delivery resources have no generic write or import forms" do
    records = populate(@workspace, "Alder")
    records.except(:workspaces).each do |key, record|
      get "/admin/#{key}/#{record.id}/edit"
      assert_response :not_found
      get "/admin/#{key}/imports/new"
      assert_response(key == :contacts ? :success : :not_found)
    end
  end

  private

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def populate(workspace, name)
    contact = workspace.contacts.build(name: name)
    identity = contact.build_identity(channel_type: "email", address: "#{name.downcase}@example.test")
    contact.save!
    sender = workspace.configure_ses!(region: "us-east-1", from_address: "sender@example.test",
      access_key_id: SecureRandom.hex(12), secret_access_key: SecureRandom.hex(18))
    broadcast = workspace.broadcasts.create!(name: name, topic: "updates", channel_type: "email", channel_account: sender)
    approval = broadcast.broadcast_approvals.create!(submitted_by: @user, intent: { body_markdown: "Private message" },
      sender: {}, snapshot: [], intent_digest: "synthetic")
    delivery = broadcast.deliveries.create!(broadcast_approval: approval, workspace_id: workspace.id, channel_account_id: sender.id,
      contact_id: contact.id, channel_type: "email", channel_identity_id: identity.id, address_version: 1, status: "claiming")
    { workspaces: workspace, contacts: contact, channel_identities: identity, broadcasts: broadcast, deliveries: delivery,
      suppressions: Suppression.for_identity(identity).create!(topic: "updates"),
      address_suppressions: AddressSuppression.for_identity(identity).create!(reason: "manual"), broadcast_approvals: approval }
  end
end
