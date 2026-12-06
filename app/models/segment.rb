class Segment < ApplicationRecord
  belongs_to :workspace
  validates :name, presence: true, length: { maximum: 160 }
  validate :valid_predicate

  def preview
    relation = Segments::PredicateCompiler.new(predicate).matches(workspace)
    Contact.transaction do
      { count: relation.count, samples: relation.order(:id).limit(10).map { |contact| { id: contact.id, name: contact.display_name } } }
    end
  end

  private

  def valid_predicate
    Segments::PredicateCompiler.new(predicate)
  rescue Segments::InvalidPredicateError => error
    errors.add(:predicate, "#{error.path}: #{error.message}")
  end
end
