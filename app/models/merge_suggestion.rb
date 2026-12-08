# Two open Opportunities that look like the same one (release one spec, section 9). Never merged
# by itself: the owner merges them by hand, or says they are not the same.
class MergeSuggestion < ApplicationRecord
  STATES = { open: "open", merged: "merged", not_same: "not_same" }.freeze

  belongs_to :opportunity
  belongs_to :other_opportunity, class_name: "Opportunity"
  belongs_to :email, optional: true

  enum :state, STATES, validate: true

  validates :reason, presence: true
  validate :two_different_opportunities

  scope :involving, ->(opportunity) { where(opportunity:).or(where(other_opportunity: opportunity)) }

  def opportunities
    [ opportunity, other_opportunity ]
  end

  def not_the_same!
    update!(state: :not_same)
  end

  private

  def two_different_opportunities
    errors.add(:other_opportunity, "must be another Opportunity") if opportunity_id && opportunity_id == other_opportunity_id
  end
end
