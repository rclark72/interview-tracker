# Two open Opportunities that look like the same one (release one spec, section 9), but not surely
# enough for an AutomaticMerge. The owner merges them by hand, or says they are not the same. Each
# pair is suggested once, kept lower id first, so a pair the owner called not the same is never
# suggested again, nor merged automatically.
class MergeSuggestion < ApplicationRecord
  STATES = { open: "open", merged: "merged", not_same: "not_same" }.freeze

  # Why the applier suggests one, as the Review list shows it.
  REASONS = {
    similar_role: "Same Company, similar Role titles",
    revealed_company: "This Email revealed the Company, which already has an open Opportunity",
    merged_by_hand: "You merged them, then undid the merge"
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
  # The pair of the two Opportunity ids, in either order: as stored, the lower first.
  scope :of_pair, ->(first_id, second_id) { where(opportunity_id: [ first_id, second_id ].min, other_opportunity_id: [ first_id, second_id ].max) }

  # Suggests merging two Opportunities for one of the REASONS unless the pair was already
  # suggested, in any state. Returns the new suggestion, or nil.
  def self.suggest!(first, second, reason:, email: nil)
    return if first.id == second.id

    low, high = [ first.id, second.id ].sort
    return if exists?(opportunity_id: low, other_opportunity_id: high)

    create!(opportunity_id: low, other_opportunity_id: high, reason: REASONS.fetch(reason), email:)
  end

  # From a hand merge of one Opportunity into another: the pair's own suggestion is answered, and
  # the merged-away one's suggestions with third Opportunities move to the kept one, unless the
  # kept one already has that pair.
  def self.reassign(from:, to:)
    low, high = [ from.id, to.id ].sort
    where(opportunity_id: low, other_opportunity_id: high).update_all(state: "merged")

    involving(from).where.not(opportunity_id: low, other_opportunity_id: high).find_each do |suggestion|
      third_id = (suggestion.opportunities.map(&:id) - [ from.id ]).first
      pair = [ to.id, third_id ].sort
      if exists?(opportunity_id: pair.first, other_opportunity_id: pair.last)
        suggestion.destroy!
      else
        suggestion.update!(opportunity_id: pair.first, other_opportunity_id: pair.last)
      end
    end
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
