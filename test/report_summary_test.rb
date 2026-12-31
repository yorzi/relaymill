require_relative "../config/environment"
require "rails/test_help"

class ReportSummaryTest < ActionView::TestCase
  include BroadcastApprovalsHelper
  include ReportSummaryHelper

  Report = Data.define(:current, :provider_name, :available_filters)

  setup do
    @workspace, @broadcast, @approval = 1, 2, 3
  end

  test "a partially recorded request keeps the rest separate from suppressed recipients" do
    report = Report.new({ "suppressed" => 1 }, "SES", [ [ "suppressed", 1 ] ])
    render partial: "broadcast_approvals/report_summary", locals: { report:, total: 6 }
    assert_select ".report-legend li", count: 2
    assert_select "[data-state=suppressed] a[href*='results=suppressed']", count: 1
    assert_select "[data-state=unrecorded] strong", text: "5"
    assert_select "[data-state=unrecorded] a", count: 0
    assert_equal({ "unrecorded" => 6 }, report_distribution({}, 6))
  end

  test "overlapping acceptance, delivery and complaint evidence contributes one current status" do
    report = Report.new({ "complained" => 1 }, "SES", [ [ "accepted", 1 ], [ "delivered", 1 ], [ "complained", 1 ] ])
    render partial: "broadcast_approvals/report_summary", locals: { report:, total: 1 }
    assert_select ".report-bar[aria-hidden=true] span", count: 1
    assert_select ".report-legend li", count: 1
    assert_select "[data-state=complained] strong", text: "1"
    assert_select ".report-legend a", count: 0
  end

  test "SMTP keeps the hold visible without offering feedback or a resend" do
    report = Report.new({ "provider_accepted" => 1, "unknown" => 2 }, "SMTP", [ [ "unconfirmed", 2 ], [ "accepted", 1 ] ])
    I18n.with_locale(:"zh-CN") do
      render partial: "broadcast_approvals/report_summary", locals: { report:, total: 3 }
    end
    assert_select ".report-hold [role=status]", text: /2 人等待确认.*SMTP/
    assert_select ".report-hold form, .report-hold button, [data-state=provider_accepted] a", count: 0
    assert_select ".report-legend a[href*='results=unconfirmed']", count: 1
    assert_select ".report-legend li", count: 2
  end

  test "an invalid breakdown never fabricates totals" do
    assert_nil report_distribution({ "unknown" => 3 }, 2)
    assert_nil report_distribution({ "other" => 1 }, 1)
    assert_nil report_distribution({}, 0)
  end
end
