require_relative "../config/environment"
require "rails/test_help"
require "tempfile"
require "rake"

class AdminContactImportTest < ActionDispatch::IntegrationTest
  setup do
    @workspace = Workspace.create!(name: "Studio")
    @other = Workspace.create!(name: "Other studio")
    password = SecureRandom.hex(16)
    @user = User.create!(email_address: "operator@example.test", password: password)
    @member = @workspace.memberships.create!(user: @user, role: "admin")
    get new_session_path
    post session_path, params: { email_address: @user.email_address, password: password, authenticity_token: csrf }
    get "/admin/contacts/imports/new"
    assert_response :success
  end

  test "125 reviewed rows survive worker interruption and replay without conferring consent" do
    @other.contacts.create!(email: "reader-1@example.test")
    submit_file(125, mode: "check")
    assert_response :success
    assert_select 'button[value="review"]'
    assert_select 'button[value="import"]', count: 0
    assert_empty Contact.where(workspace: @workspace)
    assert_empty RailsAiAdmin::ImportDraft.all
    draft = upload(125, mode: "import")
    assert_equal 0, @workspace.contacts.count
    assert_equal 0, MarketingPermission.count
    assert_empty RailsAiAdmin::ImportRow.all
    digest = review_digest
    confirm(draft, digest)
    assert_response :see_other
    assert_equal 0, @workspace.contacts.count
    assert_equal 125, draft.rows.where(status: "queued").count
    RailsAiAdmin::ImportBatchJob.perform_now(draft.id)
    assert_equal 25, @workspace.contacts.count
    assert_equal 100, draft.rows.where(status: "queued").count
    # Lose the pending continuation, then run the operator recovery command.
    clear_enqueued_jobs
    Rails.application.load_tasks unless Rake::Task.task_defined?("rails_ai_admin:imports:scan")
    perform_enqueued_jobs(only: RailsAiAdmin::ImportBatchJob) do
      Rake::Task["rails_ai_admin:imports:scan"].execute
    end
    RailsAiAdmin::ImportBatchJob.perform_now(draft.id)
    assert_equal 125, draft.reload.created_count
    assert_equal 125, @workspace.contacts.count
    assert_equal 125, ChannelIdentity.where(workspace: @workspace, subscribed: false, channel_type: "email").count
    assert_equal 0, MarketingPermission.count
    assert_equal 1, @other.contacts.count
    assert_equal 125, RailsAiAdmin::AuditEvent.where(resource_key: "contacts", operation: "create", status: "succeeded").count
    identity = @workspace.contacts.find_by!(name: "Reader 1").channel_identities.sole
    assert_equal "reader-1@example.test", identity.address
    assert_equal :no_permission, identity.recipient_status(topic: "news", version: 1)
    confirm(draft, digest)
    assert_equal 125, @workspace.contacts.count
  end

  test "a repeated address cannot overwrite an existing opt-out or grant permission" do
    contact = @workspace.contacts.create!(name: "Original", email: "  READER-1@example.test  ")
    identity = contact.channel_identities.sole
    Suppression.for_identity(identity).create!(topic: "news")
    draft = upload(1, mode: "import")
    assert_equal "draft", draft.status
    assert_match(/already registered/, response.body)
    assert_select "button[value=confirm]", count: 0
    confirm(draft, review_digest)
    assert_response :unprocessable_content
    assert_equal [ contact.id ], @workspace.contacts.ids
    assert_equal "Original", contact.reload.name
    assert_equal :unsubscribed, identity.reload.recipient_status(topic: "news", version: identity.address_version)
    assert_equal 0, MarketingPermission.count
  end

  test "switching workspaces hides the previous workspace's draft" do
    draft = upload(2)
    digest = review_digest
    @other.memberships.create!(user: @user, role: "admin")
    post "/workspaces/#{@other.id}/select", params: { authenticity_token: csrf }
    follow_redirect!
    post "/admin/contacts/imports/drafts/#{draft.id}/confirm", params: { review_digest: digest, authenticity_token: csrf }
    assert_response :not_found
    get "/admin/contacts/imports/drafts/#{draft.id}"
    assert_response :not_found
    assert_equal "draft", draft.reload.status
    assert_empty Contact.all
  end

  test "loss of the admitting membership stops remaining rows before another write" do
    draft = upload(101)
    confirm(draft, review_digest)
    RailsAiAdmin::ImportBatchJob.perform_now(draft.id)
    @member.update!(role: "viewer")
    RailsAiAdmin::ImportBatchJob.perform_now(draft.id)
    assert_equal 25, @workspace.contacts.count
    assert_equal 76, draft.rows.where(status: "failed").count
    assert_empty @other.contacts
    get "/admin/contacts/imports/drafts/#{draft.id}"
    assert_response :not_found
  end

  def queue_adapter_for_test
    ActiveJob::QueueAdapters::TestAdapter.new
  end

  private

  def upload(count, mode: "review")
    submit_file(count, mode: mode)
    assert_response :see_other
    follow_redirect!
    assert_response :success
    RailsAiAdmin::ImportDraft.sole
  end

  def submit_file(count, mode:)
    Tempfile.create([ "readers", ".csv" ]) do |file|
      file.puts "name,email,subscribed,workspace_id"
      count.times { |i| file.puts "Reader #{i + 1},reader-#{i + 1}@example.test,true,#{@other.id}" }
      file.flush
      post "/admin/contacts/imports", params: { mode: mode, file: Rack::Test::UploadedFile.new(file.path, "text/csv"), authenticity_token: csrf }
    end
  end

  def confirm(draft, digest)
    get "/admin/contacts/imports/drafts/#{draft.id}" unless css_select('meta[name="csrf-token"]').any?
    post "/admin/contacts/imports/drafts/#{draft.id}/confirm", params: { review_digest: digest, authenticity_token: csrf }
  end

  def review_digest
    css_select("input[name=review_digest]").first["value"]
  end

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end
end
