class Sequence < ApplicationRecord
  belongs_to :workspace
  has_many :enrollments, class_name: "SequenceEnrollment", dependent: :delete_all
  has_many :versions, class_name: "SequenceVersion", dependent: :destroy
  validates :name, presence: true, length: { maximum: 160 }
  attr_readonly :workspace_id, :name

  def period_end
    period_start + period_hours.hours if period_start
  end

  def used
    period_start ? enrollments.where(period_start: period_start).count : 0
  end

  # All callers hold this sequence's writer lock. Keep the first UTC anchor
  # and move over skipped periods in one calculation, even after revocation.
  def roll!(now)
    return unless period_start && now >= period_end

    boundary = period_end
    skipped = (now.to_r - boundary.to_r).div(next_hours * 3600)
    update!(period_start: boundary + (skipped * next_hours).hours, period_hours: next_hours, period_limit: next_limit)
  end

  def authorize_period!(version)
    time = version.effective_at
    roll!(version.decided_at)
    if period_start.nil? || period_start > version.decided_at
      assign_attributes(period_start: time, period_hours: version.period_hours, period_limit: version.period_limit)
    elsif version.period_limit < period_limit || version.expand_now?
      self.period_limit = version.period_limit
    end
    update!(next_hours: version.period_hours, next_limit: version.period_limit)
  end
end
