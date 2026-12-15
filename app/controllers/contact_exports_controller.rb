require "tempfile"

class ContactExportsController < ApplicationController
  before_action :no_store
  before_action :require_workspace_admin
  before_action :require_report_access
  before_action :load_export, only: %i[show resume download]
  around_action :use_account_language
  rescue_from RailsAiAdmin::AccessDenied, with: -> { head :forbidden }

  def index
    @count, = @report.size_and_limit
    @exports = ContactExport.visible(@context).limit(10)
  end

  def create
    @export = ContactExport.request!(@context)
    schedule
  end

  def show
  end

  def resume
    if @export.status == "preparing"
      @export.audit!("requested", "RESUME")
      schedule
    else
      redirect_to report_path, status: :see_other
    end
  end

  def download
    part = params[:part]
    raise ActiveRecord::RecordNotFound if !part.nil? && !/\A[1-9]\d{0,8}\z/.match?(part.to_s)

    # Validate the complete requested file before sending the first byte.
    # The unnamed file is released on a normal or interrupted response.
    file = Tempfile.create(anonymous: true).binmode
    ContactExport.uncached { @export.write_to(file, part: part&.to_i) }
    file.rewind
    suffix = part ? "-part-#{part}" : ""
    name = "contact-report-#{@export.reference.first(8)}#{suffix}.csv"
    send_file_headers!(filename: name, type: "text/csv; charset=utf-8", disposition: "attachment")
    response.headers["Content-Length"] = file.size.to_s
    chunks = Enumerator.new do |output|
      while (chunk = file.read(64.kilobytes))
        output << chunk
      end
    end
    self.response_body = Rack::BodyProxy.new(chunks) { file.close }
    streaming = true
  rescue ContactExport::Changed
    redirect_to report_path, status: :see_other
  ensure
    file&.close unless streaming
  end

  private

  def use_account_language(&block)
    I18n.with_locale(current_user.locale, &block)
  end

  def require_report_access
    @context = AdminContext.new.resolve(self)
    @report = ContactReport.new(@context)
  end

  def load_export
    @export = ContactExport.visible(@context).find_by!(reference: params[:reference])
  end

  def schedule
    flash[:alert] = t("contact_exports.queue_error") unless @export.enqueue
    redirect_to report_path, status: :see_other
  end

  def report_path
    admin_workspace_contact_export_path(@workspace, @export.reference)
  end
end
