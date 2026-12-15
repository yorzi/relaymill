class ContactExport < ApplicationRecord
  class Changed < StandardError; end
  LIFETIME = 24.hours
  belongs_to :workspace
  belongs_to :user

  def self.visible(context)
    where(workspace: context.tenant, user: context.actor, security_version: context.security_version)
      .where(created_at: LIFETIME.ago..).order(id: :desc)
  end

  def self.request!(context)
    transaction do
      total, last = ContactReport.new(context).size_and_limit
      export = create!(user: context.actor, workspace: context.tenant, security_version: context.security_version,
        reference: SecureRandom.uuid, last_contact_id: last, total: total)
      export.audit!("requested", "REQUESTED")
      export
    end
  end

  def enqueue
    job = ContactExportJob.perform_later(id, parts.size)
    audit!("failed", "ENQUEUE_FAILED") unless job
    job
  rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
    audit!("failed", "ENQUEUE_FAILED")
    false
  end

  def prepare_part!(index)
    with_lock do
      return false unless status == "preparing" && parts.size == index && active?

      begin
        page = report.page(after: parts.last&.first || 0, through: last_contact_id, offset: processed)
      rescue RailsAiAdmin::AccessDenied
        update!(status: "revoked")
        audit!("failed", "FORBIDDEN", origin: "job")
        return false
      end
      if page.count != [ ContactReport::SIZE, total - processed ].min
        record_change!("job")
        return false
      end
      # Save the boundary and checksum, never a copy of the exported rows.
      self.parts = parts + [ [ page.last_id || 0, page.digest ] ]
      self.processed += page.count
      self.status = "ready" if processed == total
      save!
      audit!("succeeded", "PREPARED", origin: "job") if status == "ready"
      status == "preparing"
    end
  end

  def write_to(io, part: nil)
    raise ActiveRecord::RecordNotFound unless active? && status == "ready"
    raise ActiveRecord::RecordNotFound if part && !part.between?(1, parts.size)

    io.write(ContactReport::HEADER)
    indexes = part ? [ part - 1 ] : (0...parts.size)
    indexes.each do |index|
      upper, digest = parts.fetch(index)
      lower = index.zero? ? 0 : parts.fetch(index - 1).first
      page = report.page(after: lower, through: upper, offset: index * ContactReport::SIZE)
      if page.digest != digest
        record_change!("ui")
        raise Changed
      end
      io.write(page.csv)
    end
    reload
    raise ActiveRecord::RecordNotFound unless active? && status == "ready"
    report
    audit!("succeeded", part ? "PART_#{part}" : "DOWNLOAD")
  end

  def audit!(state, code, origin: "ui")
    RailsAiAdmin::AuditEvent.create!(actor_ref: actor_ref, tenant_ref: tenant_ref, resource_key: "contacts",
      operation: "export", status: state, code: code, correlation_ref: reference, origin: origin,
      changed_fields: ContactReport::COLUMNS, created_at: Time.current)
  end

  private

  def active?
    created_at > LIFETIME.ago
  end

  def actor_ref = "raa:actor:User:#{user_id}"
  def tenant_ref = "raa:tenant:Workspace:#{workspace_id}"

  def report
    context = AdminContext.new.resolve_job(actor_ref: actor_ref, tenant_ref: tenant_ref, security_version: security_version)
    ContactReport.new(context)
  end

  def record_change!(origin)
    update!(status: "changed")
    audit!("failed", "SOURCE_CHANGED", origin: origin)
  end
end
