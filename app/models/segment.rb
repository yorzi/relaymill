class Segment < ApplicationRecord
  belongs_to :workspace
  validates :name, presence: true, length: { maximum: 160 }
  after_update :invalidate_predicate_approvals, if: :saved_change_to_predicate?
  validate :valid_predicate

  def preview
    relation = Segments::PredicateCompiler.new(predicate).matches(workspace)
    Contact.transaction(joinable: false) do
      { count: relation.count, samples: relation.order(:id).limit(10).map { |contact| { id: contact.id, name: contact.display_name } } }
    end
  end

  private

  def invalidate_predicate_approvals
    SequenceVersion.current.where(segment_id: id).find_each(&:supersede!)
    BroadcastApproval.current.where(broadcast_id: Broadcast.where(segment_id: id)).update_all(status: "superseded", updated_at: Time.current)
  end

  def valid_predicate
    Segments::PredicateCompiler.new(predicate)
  rescue Segments::InvalidPredicateError => error
    errors.add(:predicate, "#{error.path}: #{error.message}")
  end
end
