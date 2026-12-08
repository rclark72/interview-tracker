# One LLM call about one Email, kept whole: the model and prompt version, the input it was given,
# the raw answer, tokens and time (release one spec, section 8). The applier reads the answer;
# replay reads the rest. An Extraction with an error has no answer to apply.
class Extraction < ApplicationRecord
  KINDS = { main: "main", sent_mail: "sent_mail" }.freeze
  CANDIDATE_SOURCES = { thread: "thread", shortlist: "shortlist" }.freeze

  belongs_to :email
  # The one Opportunity a sent-mail call is about.
  belongs_to :opportunity, optional: true

  enum :kind, KINDS, validate: true
  enum :candidate_source, CANDIDATE_SOURCES, prefix: :candidates_from, validate: { allow_nil: true }

  validates :provider, :model, :prompt_version, :input, presence: true
  validates :opportunity, presence: true, if: :sent_mail?

  scope :answered, -> { where(error: nil).where.not(answer: nil) }

  def answered? = error.nil? && !answer.nil?

  def candidates
    Opportunity.where(id: candidate_ids)
  end
end
