class ContactExportJob < ApplicationJob
  queue_as { RailsAiAdmin.configuration.queue_name }

  def perform(id, part)
    export = ContactExport.find_by(id: id)
    return unless export

    # A new job can continue after the last durable checkpoint. Two workers
    # never claim the same part or publish two completion receipts.
    ContactExport.uncached do
      while export.prepare_part!(part)
        part += 1
      end
    end
  rescue ActiveRecord::RecordNotFound
    # The expiry sweep or removal of the workspace can end preparation.
    raise if ContactExport.exists?(id)
  end
end
