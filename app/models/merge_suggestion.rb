# Two records of one kind that look like the same one, but not surely enough for an Automatic
# merge (docs/adr/0004-every-merge-automatic-and-undoable.md): two Opportunities (release one
# spec, section 9), two Companies, two Agencies or two Contacts (LikelyDuplicates). The owner
# merges them by hand, or says they are not the same. Each pair is suggested once, kept lower id
# first however it is given (order_pair), so a pair the owner called not the same is never
# suggested again, nor merged automatically (Merge.not_same?).
class MergeSuggestion < ApplicationRecord
  STATES = { open: "open", merged: "merged", not_same: "not_same" }.freeze

  # Why the tracker suggests one, as the Review list shows it.
  REASONS = {
    similar_role: "Same Company, similar Role titles",
    revealed_company: "This Email revealed the Company, which already has an open Opportunity",
    merged_by_hand: "You merged them, then undid the merge",
    renamed: "You renamed one to the other's name, then undid the merge",
    # Two Companies or two Agencies made with one name before names matched with legal suffixes
    # aside, merged by the one-time pass (ExistingDuplicates).
    same_name: "The same name, once case, punctuation and legal suffixes are ignored",
    company_profile_match: "A Company profile shows they are the same: the same website or LinkedIn page, or one's website on the other's email domains",
    close_names: "Close names: every word of one is in the other",
    same_first_name: "Same first name, and one is known by first name only",
    different_profiles: "Same name, but each has a different confirmed Contact profile",
    # Why an Automatic merge of two Contacts was made (AutomaticContactMerge), kept on the pair
    # once it is undone.
    same_full_name: "Same full name at one Company or Agency",
    same_profile: "Same confirmed Contact profile"
  }.freeze

  belongs_to :record, polymorphic: true
  belongs_to :other_record, polymorphic: true
  belongs_to :email, optional: true

  enum :state, STATES, validate: true

  before_validation :order_pair
  validates :reason, presence: true
  # Any kind that merges (HandMerge::KINDS).
  validates :record_type, inclusion: { in: ->(_) { HandMerge::KINDS.keys.map(&:polymorphic_name) } }
  validates :other_record_id, uniqueness: { scope: %i[record_type record_id] }
  validate :two_different_records_of_one_kind

  scope :of_opportunities, -> { where(record_type: Opportunity.polymorphic_name) }
  scope :involving, ->(record) { where(record:).or(where(other_record: record)) }
  # The pair of two records of one kind, in either order: as stored, the lower id first.
  scope :of_pair, ->(first, second) do
    where(record_type: first.class.polymorphic_name, record_id: [ first.id, second.id ].min, other_record_id: [ first.id, second.id ].max)
  end

  # Suggests merging two records of one kind for one of the REASONS unless the pair was already
  # suggested, in any state, or a Merge of the two was undone. Returns the new suggestion, or nil.
  def self.suggest!(first, second, reason:, email: nil)
    raise ArgumentError, "only two records of one kind are suggested" unless first.class == second.class
    return if first.id == second.id || of_pair(first, second).exists? || Merge.not_same?(first, second)

    create!(record: first, other_record: second, reason: REASONS.fetch(reason), email:)
  end

  # From a Merge of one record into another: the pair's own suggestion is answered, and the
  # merged-away one's suggestions with third records move to the kept one, unless the kept one
  # already has that pair.
  def self.reassign(from:, to:)
    of_pair(from, to).update_all(state: "merged")

    involving(from).where.not(id: of_pair(from, to).select(:id)).find_each do |suggestion|
      third = (suggestion.records - [ from ]).first
      if of_pair(to, third).exists?
        suggestion.destroy!
      else
        suggestion.update!(record: to, other_record: third)
      end
    end
  end

  def records
    [ record, other_record ]
  end

  # The two when they are Opportunities, which the Review list links to and an answer goes back to;
  # none for the other kinds, which have no page of their own.
  def opportunities = record.is_a?(Opportunity) ? records : []

  # What the two are, as the Review list heads them: "Companies", or "Contacts at Acme" when both
  # work at one Company or Agency.
  def heading
    employers = records.map { _1.try(:employer) }.uniq
    [ record.model_name.human.pluralize, (employers.first.name if employers.one? && employers.first) ].compact.join(" at ")
  end

  def not_the_same!
    update!(state: :not_same)
  end

  private

  def order_pair
    return unless record_id && other_record_id && record_id > other_record_id

    self.record_id, self.other_record_id = other_record_id, record_id
  end

  def two_different_records_of_one_kind
    if record_type != other_record_type
      errors.add(:other_record, "must be of the same kind")
    elsif record_id && record_id == other_record_id
      errors.add(:other_record, "must be another #{record_type}")
    end
  end
end
