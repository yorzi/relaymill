# frozen_string_literal: true

class IndexOpenQueueKeys < ActiveRecord::Migration[8.1]
  def change
    add_index :solid_queue_jobs, %i[class_name finished_at concurrency_key],
      where: "finished_at IS NULL AND concurrency_key IS NOT NULL",
      name: "index_solid_queue_jobs_on_open_keys"
  end
end
