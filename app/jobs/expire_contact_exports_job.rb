class ExpireContactExportsJob < ApplicationJob
  def perform
    ContactExport.where(created_at: ..ContactExport::LIFETIME.ago).in_batches.delete_all
  end
end
