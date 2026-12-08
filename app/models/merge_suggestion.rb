# A proposal that two Opportunities are the same, for the owner to merge or dismiss (release one
# spec, section 9). The tracker never merges on its own. Each pair is suggested once: the pair is
# kept lower id first, and a dismissed pair is never suggested again.
class MergeSuggestion < ApplicationRecord
  STATES = { open: "open", merged: "merged", dismissed: "dismissed" }.freeze

  # similar_role: two open Opportunities share a Company and have similar Role titles.
  # revealed_company: an Email revealed a Company that already had an open Opportunity.
  REASONS = { similar_role: "similar_role", revealed_company: "revealed_company" }.freeze

  belongs_to :opportunity
  belongs_to :other_opportunity, class_name: "Opportunity"
  # The Email whose reading raised it.
  belongs_to :email, optional: true

  enum :state, STATES, validate: true
  enum :reason, REASONS, validate: true

  before_validation :order_pair
  validates :other_opportunity_id, uniqueness: { scope: :opportunity_id }
  validate :two_different_opportunities

  scope :involving, ->(opportunity) { where(opportunity:).or(where(other_opportunity: opportunity)) }

  # Suggests merging two Opportunities unless the pair was already suggested, in any state.
  # Returns the new suggestion, or nil.
  def self.suggest!(first, second, reason:, email: nil)
    return if first.id == second.id

    low, high = [ first.id, second.id ].sort
    return if exists?(opportunity_id: low, other_opportunity_id: high)

    create!(opportunity_id: low, other_opportunity_id: high, reason:, email:)
  end

  def opportunities
    [ opportunity, other_opportunity ]
  end

  private

  def order_pair
    return unless opportunity_id && other_opportunity_id && opportunity_id > other_opportunity_id

    self.opportunity_id, self.other_opportunity_id = other_opportunity_id, opportunity_id
  end

  def two_different_opportunities
    errors.add(:other_opportunity, "must be a different Opportunity") if opportunity_id == other_opportunity_id
  end
end
