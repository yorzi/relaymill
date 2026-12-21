# frozen_string_literal: true

phase = ARGV.fetch(0)
raise unless %w[prepare reopen].include?(phase) && ENV["RAILS_ENV"] == "production" && Dir.pwd == "/rails" &&
  __dir__ == "/tmp/guide-check" && File.realpath(ENV.fetch("RELAYMILL_STORAGE_DIR")) == "#{__dir__}/stores" &&
  ENV["RELAYMILL_KEY_FILE"] == "#{__dir__}/instance.keys"
review = phase == "reopen"
raise unless (ENV["RELAYMILL_RESTORE_REVIEW"] == "1") == review && (ENV["RELAYMILL_PAUSE_DISPATCH"] == "1") != review

require File.expand_path("config/environment")
require "action_dispatch/testing/integration"
require "nokogiri"

raise unless Broadcasts.dispatch_paused?
password = File.read(File.join(__dir__, "password"))
unless review
  raise unless User.none? && Workspace.none?
  InstanceBootstrap.claim!(token: InstanceBootstrap.issue!, email_address: "english@example.test",
    password:, workspace_name: "Guide rehearsal", locale: "en")
  second = User.create!(email_address: "chinese@example.test", password:, locale: "zh-CN")
  Workspace.sole.memberships.create!(user: second, role: "admin")
end

workspace = Workspace.sole
routes = Rails.application.routes.url_helpers
guide = routes.workspace_guide_path(workspace)
raise unless workspace.memberships.count == 2 && McpToken.none?
{ "en" => "zh-CN", "zh-CN" => "en" }.each do |account, temporary|
  user = User.find_sole_by(locale: account)
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.host! "localhost"
  browser.https!
  browser.get "/session/new"
  token = Nokogiri::HTML5(browser.response.body).at_css("meta[name='csrf-token']")["content"]
  browser.post "/session", params: { email_address: user.email_address, password:, authenticity_token: token }
  raise unless browser.response.redirect?

  read = lambda do |path, language|
    browser.get path
    raise unless browser.response.status == 200 && browser.response.headers["Cache-Control"].include?("no-store")
    page = Nokogiri::HTML5(browser.response.body)
    raise unless page.at_css("html")["lang"] == language
    page
  end
  first = read.call(guide, account)
  raise if first.at_css("#guide-language")
  switch = first.css("main.workspace-guide header a[hreflang]").sole["href"]
  raise unless switch == routes.workspace_guide_path(workspace, locale: temporary)
  changed = read.call(switch, temporary)
  hint = changed.css("main.workspace-guide #guide-language").sole.text
  raise unless hint.match?(temporary == "en" ? /account language, Simplified Chinese/ : /账号语言（英语）/)
  raise unless changed.css("#restore-checks").size == (review ? 1 : 0)
  if review
    access = changed.css("#restore-checks a").sole["href"]
    raise unless access == routes.workspace_mcp_tokens_path(workspace, anchor: "restore-grants")
    grants = read.call(access.split("#").first, account)
    raise unless grants.at_css("#restore-grants")
    back = grants.css("#schedule-reminder a").sole["href"]
    raise unless back == "#{guide}#scheduled-broadcasts"
    returned = read.call(back.split("#").first, account)
    raise unless returned.at_css("#scheduled-broadcasts") && !returned.at_css("#guide-language")
  end
  raise unless user.reload.locale == account && McpToken.none? && SolidQueue::Job.none?
end
puts "PASS #{phase}"
