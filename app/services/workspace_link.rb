# A saved link describes a read-only page. Rebuild it from named routes, never
# from a submitted URL. The view and the switch both require fresh membership.
class WorkspaceLink < Data.define(:page, :ids, :filters)
  Route = Data.define(:keys, :filters, :path, :allowed)
  POSITIVE = ->(value) { value.is_a?(String) && /\A[1-9]\d{0,18}\z/.match?(value) && value.to_i < 2**63 }
  REPORT = Broadcasts::DeliveryReport
  RESULTS = REPORT::FILTERS.keys + REPORT::RECEIPT_EVENTS + REPORT::ATTEMPT_FILTERS

  def self.route(controller, action)
    helpers = Rails.application.routes.url_helpers
    case [ controller, action ]
    when %w[workspace_guides show]
      Route.new([], { "locale" => %w[en zh-CN], "before" => POSITIVE,
        "deliveries_before" => POSITIVE, "steps_before" => POSITIVE },
        ->(workspace, filters) { helpers.workspace_guide_path(workspace, **filters) }, nil)
    when %w[workspace_reviews index]
      Route.new([], { "kind" => %w[broadcasts sequences], "view" => %w[pending history],
        "inactive" => %w[1], "before" => POSITIVE },
        ->(workspace, filters) { helpers.workspace_reviews_path(workspace, **filters) }, nil)
    when %w[broadcast_approvals show]
      Route.new(%i[broadcast_id id], { "recipients_page" => POSITIVE, "attempt" => POSITIVE,
        "results" => RESULTS, "after" => ->(n) { n == "0" || POSITIVE.call(n) } },
        ->(workspace, broadcast, id, filters) { helpers.workspace_broadcast_approval_path(workspace, broadcast, id, **filters) },
        ->(member, broadcast, id) {
          BroadcastApproval.joins(:broadcast).exists?(id:, broadcast_id: broadcast, broadcasts: { workspace_id: member.workspace_id })
        })
    when %w[sequences show]
      Route.new(%i[id version_id], { "before" => POSITIVE },
        ->(workspace, sequence, version, filters) { helpers.review_workspace_sequence_path(workspace, sequence, version, **filters) },
        ->(member, sequence, version) {
          SequenceVersion.joins(:sequence).exists?(id: version, sequence_id: sequence, workspace_id: member.workspace_id,
            sequences: { workspace_id: member.workspace_id })
        })
    end
  end

  def self.page_request?(request)
    request.format == Mime[:html] && request.content_mime_type != Mime[:json] && !request.xhr? && !request.path_parameters[:format] &&
      !request.headers["Turbo-Frame"] && !request.headers["X-RelayMill-Report"] &&
      %w[Purpose Sec-Purpose X-Sec-Purpose].none? { |key| request.headers[key].to_s.include?("prefetch") }
  end

  def self.read(request)
    parse(request) if page_request?(request)
  end

  # Partial refreshes can read a number but cannot initiate a workspace switch.
  def self.attempt_number(request)
    parse(request)&.filters&.fetch("attempt", nil)&.to_i
  end

  def self.parse(request)
    return unless request.get? && request.method == "GET" && request.query_string.bytesize <= 512

    path = request.path_parameters
    page = path.values_at(:controller, :action)
    rule = route(*page)
    return unless rule

    ids = path.values_at(:workspace_id, *rule.keys)
    return unless ids.all?(&POSITIVE)

    pairs = URI.decode_www_form(request.query_string)
    filters = pairs.to_h
    return unless pairs.size == filters.size && filters.all? { |key, value|
      allowed = rule.filters[key]
      allowed.is_a?(Array) ? allowed.include?(value) : allowed&.call(value)
    }
    return if filters["attempt"] && (filters["results"] || filters["after"])
    return if filters["inactive"] && (filters.fetch("kind", "broadcasts") != "broadcasts" || filters["view"] != "history")

    new(page, ids, filters)
  rescue ArgumentError
    nil
  end

  private_class_method :parse

  def self.login_path(request)
    path = request.path_parameters
    rule = route(path[:controller], path[:action])
    # Preserve the existing path-only sign-in for unrelated pages.
    return request.path unless rule && rule.keys.all? { |key| path.key?(key) }

    read(request)&.path
  end

  def path
    self.class.route(*page)&.path&.call(*ids, filters)
  end

  def membership(user)
    member = user.memberships.find_by(workspace_id: ids.first)
    rule = self.class.route(*page)
    member if member && rule && (!rule.allowed || rule.allowed.call(member, *ids.drop(1)))
  end
end
