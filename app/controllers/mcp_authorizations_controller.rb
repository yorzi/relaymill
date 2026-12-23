class McpAuthorizationsController < ApplicationController
  prepend_before_action :require_issuer
  around_action :use_member_language
  FIELDS = %i[client_id response_type redirect_uri scope state code_challenge code_challenge_method resource].freeze

  def new
    session.delete(:mcp_consent)
    fields = request_fields
    return invalid unless fields && prepare(fields)

    @consent_id = SecureRandom.urlsafe_base64
    session[:mcp_consent] = { id: @consent_id, fields: fields, login: current_session.id, expires: 5.minutes.from_now.to_i }
    @memberships = current_user.memberships.includes(:workspace).order(:id)
    @memberships = @memberships.where(role: %w[admin editor]) if @write
  end

  def create
    pending = session.delete(:mcp_consent)
    return interrupted unless pending && pending["login"] == current_session.id && pending["expires"] > Time.current.to_i &&
      pending["id"] == params[:consent_id] && request.query_string.empty?

    fields = pending.fetch("fields").symbolize_keys
    return interrupted unless prepare(fields)
    return callback(error: "access_denied") if params[:decision] == "deny"
    return interrupted unless params[:decision] == "allow" && params[:membership_id].to_s.match?(/\A[1-9]\d*\z/)

    choices = McpToken.broadcast_choices(request.request_parameters, read: @read, write: @write)
    return interrupted unless choices

    member = current_user.memberships.find_by(id: params[:membership_id])
    return interrupted(:forbidden) unless member

    grant = member.with_lock do
      next if @write && !%w[admin editor].include?(member.role)
      next unless prepare(fields.merge(choices, membership_id: member.id, workspace_id: member.workspace_id))

      Doorkeeper::OAuth::Authorization::Code.new(@authorization, current_user).issue_token!
    end
    return interrupted(:forbidden) unless grant

    callback(code: grant.plaintext_token)
  rescue ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey
    interrupted(:forbidden)
  end

  private

  def require_issuer
    response.set_header("Cache-Control", "no-store")
    response.set_header("Referrer-Policy", "same-origin")
    response.set_header("X-Frame-Options", "DENY")
    @issuer = McpOauth.issuer(request)
    head :not_found unless @issuer
  end

  def remember_return_path
    # The normal sign-in flow keeps only a path. Preserve just this bounded
    # local request, then validate it again after the login session rotates.
    session[:return_after_login] = request.fullpath if action_name == "new" && request_fields
  end

  def request_fields
    return unless request.get? && request.query_string.bytesize <= 1600

    pairs = URI.decode_www_form(request.query_string)
    return unless pairs.size == pairs.to_h.size && (pairs.map(&:first) - FIELDS.map(&:to_s)).empty?

    pairs.to_h.symbolize_keys
  rescue ArgumentError
    nil
  end

  def prepare(fields)
    fields[:scope] ||= "mcp:read"
    return unless fields[:resource] == "#{@issuer}/mcp" && fields[:response_type] == "code" &&
      fields[:code_challenge_method] == "S256" && fields[:code_challenge].to_s.match?(/\A[A-Za-z0-9_-]{43}\z/)
    return unless fields[:scope].match?(/\Amcp:(?:read|write)(?: mcp:(?:read|write))?\z/)
    return if fields.key?(:state) && !fields[:state].match?(/\A[!-~]{1,256}\z/)

    @authorization = Doorkeeper::OAuth::PreAuthorization.new(Doorkeeper.config, fields, current_user)
    return unless @authorization.authorizable?

    @client = @authorization.client.application
    return unless @client.issuer == @issuer && !@client.confidential? && @client.redirect_uri.lines(chomp: true).include?(fields[:redirect_uri])

    @callback = URI.parse(fields.fetch(:redirect_uri))
    return if URI.decode_www_form(@callback.query.to_s).any? { |name, _| %w[code error state iss].include?(name) }

    scopes = fields.fetch(:scope).split
    @read = scopes.include?("mcp:read")
    @write = scopes.include?("mcp:write")
    scopes == scopes.uniq && (scopes - @client.scopes.to_a).empty?
  rescue URI::InvalidURIError, ArgumentError
    false
  end

  def interrupted(status = :bad_request)
    if request.form_data? && request.accepts.first == Mime[:html]
      render :interrupted, status: status, locals: { permission_changed: status == :forbidden }
    elsif status == :forbidden
      head :forbidden
    else
      invalid
    end
  end

  def invalid
    render json: { error: "invalid_request" }, status: :bad_request
  end

  def callback(result)
    result[:state] = @authorization.state if @authorization.state
    result[:iss] = @issuer
    @callback.query = [ @callback.query.presence, URI.encode_www_form(result) ].compact.join("&")
    # The exact registered loopback URL was verified above. Keep codes out
    # of redirect instrumentation and off the rendered page.
    response.set_header("Location", @callback.to_s)
    head :see_other
  end
end
