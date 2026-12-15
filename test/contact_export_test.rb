require_relative "../config/environment"
require "rails/test_help"

class ContactExportTest < ActionDispatch::IntegrationTest
  def queue_adapter_for_test
    ActiveJob::QueueAdapters::TestAdapter.new
  end

  setup do
    @prefix = Rack::Attack.cache.prefix
    Rack::Attack.cache.prefix = "contact-export-#{SecureRandom.hex(6)}"
    @user = User.create!(email_address: "operator@example.test", password: SecureRandom.hex(16))
    @workspace = Workspace.create!(name: "North")
    @other = Workspace.create!(name: "South")
    @membership = @workspace.memberships.create!(user: @user, role: "admin")
    @index = admin_workspace_contact_exports_path(@workspace)
    sign_in(@user)
  end

  teardown do
    Rack::Attack.cache.prefix = @prefix
  end

  test "admin report is narrower than resource reads and never exports business identifiers" do
    contact = @workspace.contacts.create!(name: "=PRIVATE", email: "private@example.test", locale: "zh-CN",
      tags: [ "private" ], external_id: "private-key", custom_attributes: { "private" => "sensitive" })
    contact.build_identity(channel_type: "slack", address: "private-user")
    contact.save!
    @other.contacts.create!(email: "elsewhere@example.test")
    get "/admin/contacts"
    assert_response :success
    assert_select "a[href=?]", @index
    post "/admin/contacts/exports", params: { authenticity_token: csrf }
    assert_response :not_found
    export = request_export
    perform_enqueued_jobs
    assert_equal "ready", export.reload.status
    download
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_match(/attachment/, response.headers["Content-Disposition"])
    table = parse
    assert_equal ContactReport::COLUMNS, table.shift
    assert_equal 1, table.size
    assert_equal [ "1", "zh-CN", contact.created_at.utc.strftime("%Y-%m"), "1", "0", "1", "0", "0", "0", "0", "0" ], table.first
    assert_no_match(/private|sensitive|example|elsewhere/i, response.body)
    events = RailsAiAdmin::AuditEvent.where(correlation_ref: export.reference).order(:id)
    assert_equal %w[REQUESTED PREPARED DOWNLOAD], events.pluck(:code)
    assert_equal [ "raa:tenant:Workspace:#{@workspace.id}" ], events.distinct.reorder(nil).pluck(:tenant_ref)
    assert_no_match(/private|sensitive|example|elsewhere/i, events.to_json + export.parts.to_json)
  end

  test "jobs resume from the saved batch and repeating work cannot change the download" do
    Contact.insert_all!(1_005.times.map { |n| { workspace_id: @workspace.id, locale: n.even? ? "zh-CN" : "en" } })
    @user.update!(locale: "zh-CN")
    export = request_export
    clear_enqueued_jobs
    assert export.prepare_part!(0)
    assert_equal 500, export.processed
    refute export.prepare_part!(0)
    assert_equal 1, export.parts.size
    get @path
    assert_select "[role=status]", text: "正在准备报表"
    post "#{@path}/download", params: { authenticity_token: csrf }
    assert_response :not_found
    @workspace.contacts.create!(email: "later@example.test")
    2.times do
      get @path
      post "#{@path}/resume", params: { authenticity_token: csrf, part: 99 }
      assert_redirected_to @path
    end
    perform_enqueued_jobs
    assert_equal "ready", export.reload.status
    assert_equal 3, export.parts.size
    assert_equal 1_005, export.processed
    assert_equal 1, RailsAiAdmin::AuditEvent.where(correlation_ref: export.reference, code: "PREPARED").count
    get @path
    assert_select "[role=status]", text: "可下载"
    download
    rows = parse.drop(1)
    assert_equal (1..1_005).to_a, rows.map { |row| row.first.to_i }
    assert_equal Array.new(1_005) { |n| n.even? ? "zh-CN" : "en" }, rows.map(&:second)
    pieces = (1..3).flat_map do |number|
      download(number)
      assert_response :success
      assert_includes response.headers["Content-Disposition"], "-part-#{number}.csv"
      parse.drop(1)
    end
    assert_equal rows, pieces
    %w[0 4 -1 2abc 001].each do |part|
      download(part)
      assert_response :not_found
    end
  end

  test "changed contacts and deletions stop stale downloads before any data is served" do
    contact = @workspace.contacts.create!(email: "reader@example.test")
    export = request_export
    perform_enqueued_jobs
    contact.update!(locale: "zh-CN")
    download
    assert_redirected_to @path
    assert_equal "changed", export.reload.status
    assert_nil response.headers["Content-Disposition"]
    download
    assert_response :not_found
    replacement = request_export
    perform_enqueued_jobs
    contact.destroy!
    download
    assert_redirected_to @path
    assert_equal "changed", replacement.reload.status
    assert_equal 2, RailsAiAdmin::AuditEvent.where(code: "SOURCE_CHANGED").count
  end

  test "deleting a later row during preparation does not publish a short report" do
    Contact.insert_all!(501.times.map { { workspace_id: @workspace.id, locale: "en" } })
    export = request_export
    clear_enqueued_jobs
    assert export.prepare_part!(0)
    @workspace.contacts.last.destroy!
    ContactExportJob.perform_now(export.id, 1)
    assert_equal "changed", export.reload.status
    assert_equal 500, export.processed
    download
    assert_response :not_found
  end

  test "changing the membership between batches revokes work even when admin is later restored" do
    Contact.insert_all!(501.times.map { { workspace_id: @workspace.id, locale: "en" } })
    export = request_export
    clear_enqueued_jobs
    assert export.prepare_part!(0)
    @membership.update!(role: "viewer")
    @membership.update!(role: "admin")
    ContactExportJob.perform_now(export.id, 1)
    assert_equal "revoked", export.reload.status
    assert_equal 500, export.processed
    get @path
    assert_response :not_found
    get @index
    assert_response :success
    assert_select "a[href=?]", @path, count: 0
  end

  test "only the initiating workspace admin may see, resume or download a report" do
    @workspace.contacts.create!(email: "local@example.test")
    request_export
    perform_enqueued_jobs
    get admin_workspace_contact_exports_path(@other)
    assert_response :not_found
    get workspace_contacts_path(@workspace)
    assert_select "a[href=?]", @index
    %w[editor viewer].each do |role|
      @membership.update!(role: role)
      get workspace_contacts_path(@workspace)
      assert_select "a[href=?]", @index, count: 0
      post @index, params: { authenticity_token: csrf }
      assert_response :forbidden
      get @path
      assert_response :forbidden
      assert_actions_denied(:forbidden)
    end
    @membership.update!(role: "admin")
    assert_actions_denied(:not_found)
    another = User.create!(email_address: "another@example.test", password: SecureRandom.hex(18))
    @workspace.memberships.create!(user: another, role: "admin")
    sign_in(another)
    get @path
    assert_response :not_found
    assert_actions_denied(:not_found)
    assert_equal 1, ContactExport.count
  end

  test "switching workspaces cannot transfer a report and expiry removes metadata while keeping the audit" do
    @other.memberships.create!(user: @user, role: "admin")
    export = request_export
    perform_enqueued_jobs
    get root_path
    post select_workspace_path(@other), params: { authenticity_token: csrf }
    get @path
    assert_response :not_found
    get admin_workspace_contact_export_path(@other, export.reference)
    assert_response :not_found
    assert_actions_denied(:not_found)
    get root_path
    post select_workspace_path(@workspace), params: { authenticity_token: csrf }
    download
    assert_equal [ ContactReport::COLUMNS ], parse
    travel 25.hours do
      get @path
      assert_response :not_found
      assert_actions_denied(:not_found)
      assert_difference("ContactExport.count", -1) { ExpireContactExportsJob.perform_now }
      assert RailsAiAdmin::AuditEvent.exists?(correlation_ref: export.reference, code: "DOWNLOAD")
    end
  end

  private

  def assert_actions_denied(status)
    %w[resume download].each do |action|
      get root_path
      post "#{@path}/#{action}", params: { authenticity_token: csrf }
      assert_response status
    end
  end

  def csrf
    css_select('meta[name="csrf-token"]').first["content"]
  end

  def sign_in(user)
    get new_session_path
    post session_path, params: { email_address: user.email_address, password: user.password, authenticity_token: csrf }
    assert_redirected_to root_path
  end

  def request_export
    get @index
    assert_response :success
    assert_enqueued_jobs 1, only: ContactExportJob do
      post @index, params: { workspace_id: @other.id, fields: [ "name", "email" ], authenticity_token: csrf }
    end
    export = ContactExport.order(:id).last
    @path = admin_workspace_contact_export_path(@workspace, export.reference)
    assert_redirected_to @path
    export
  end

  def download(part = nil)
    get @path
    assert_response :success
    post "#{@path}/download", params: { authenticity_token: csrf }.merge(part ? { part: part } : {})
  end

  def parse
    body = response.body.dup.force_encoding("UTF-8")
    assert body.start_with?("\uFEFF")
    assert body.end_with?("\r\n")
    body.delete_prefix("\uFEFF").split("\r\n").map { |line| line.split(",") }
  end
end
