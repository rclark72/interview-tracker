# Two open Opportunities that look like the same one (release one spec, section 9). Never merged
# by itself: the owner merges them by hand, or says they are not the same. Each pair is suggested
# once, kept lower id first, so a pair the owner called not the same is never suggested again.
class MergeSuggestion < ApplicationRecord
  STATES = { open: "open", merged: "merged", not_same: "not_same" }.freeze

  # Why the applier suggests one, as the Review list shows it.
  REASONS = {
    similar_role: "Same Company, similar Role titles",
    revealed_company: "This Email revealed the Company, which already has an open Opportunity"
  }.freeze

  belongs_to :opportunity
  belongs_to :other_opportunity, class_name: "Opportunity"
  belongs_to :email, optional: true

  enum :state, STATES, validate: true

  before_validation :order_pair
  validates :reason, presence: true
  validates :other_opportunity_id, uniqueness: { scope: :opportunity_id }
  validate :two_different_opportunities

  scope :involving, ->(opportunity) { where(opportunity:).or(where(other_opportunity: opportunity)) }

  # Suggests merging two Opportunities for one of the REASONS unless the pair was already
  # suggested, in any state. Returns the new suggestion, or nil.
  def self.suggest!(first, second, reason:, email: nil)
    return if first.id == second.id

    low, high = [ first.id, second.id ].sort
    return if exists?(opportunity_id: low, other_opportunity_id: high)

    create!(opportunity_id: low, other_opportunity_id: high, reason: REASONS.fetch(reason), email:)
  end

  def opportunities
    [ opportunity, other_opportunity ]
  end

  def not_the_same!
    update!(state: :not_same)
  end

  private

  def order_pair
    return unless opportunity_id && other_opportunity_id && opportunity_id > other_opportunity_id

    self.opportunity_id, self.other_opportunity_id = other_opportunity_id, opportunity_id
  end

  def two_different_opportunities
    errors.add(:other_opportunity, "must be another Opportunity") if opportunity_id && opportunity_id == other_opportunity_id
  end
end
