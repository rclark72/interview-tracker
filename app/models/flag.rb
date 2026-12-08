# A change already made from an Email that the owner should check, because it was uncertain or
# consequential (release one spec, section 9). It keeps what changed, before and after, so the
# owner can confirm it or undo it from the Review list.
class Flag < ApplicationRecord
  STATES = { open: "open", confirmed: "confirmed", undone: "undone" }.freeze

  # created: the Email started the record. matched: the Email was linked to an Opportunity.
  # field: a field was filled. stage: the Stage moved.
  CHANGE_KINDS = { created: "created", matched: "matched", field: "field", stage: "stage" }.freeze

  REASONS = {
    low_confidence: "low_confidence",
    new_company: "new_company",
    new_agency: "new_agency",
    several_candidates: "several_candidates",
    offer_or_final_stage: "offer_or_final_stage"
  }.freeze

  # The Stages whose arrival is always flagged.
  FLAGGED_STAGES = %w[offer rejected withdrawn].freeze

  belongs_to :record, polymorphic: true
  belongs_to :email

  enum :state, STATES, validate: true
  enum :change_kind, CHANGE_KINDS, validate: true
  enum :reason, REASONS, validate: true

  validates :field_name, presence: true, if: -> { field? || stage? }
end
