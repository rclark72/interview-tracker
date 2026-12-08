# One LLM call about one Email, kept whole: the model and prompt version, the input it was given,
# the raw answer, tokens and time (release one spec, section 8). The applier reads the answer;
# replay reads the rest. An Extraction with an error has no answer to apply. One that failed because
# of the LLM key says so (key_failure: wrong_key or no_credits); that is the key's fault, not the
# Email's, so it never counts toward giving up on the Email.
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
  # Failed calls that count toward giving up on an Email (EmailProcessing::MAX_FAILURES).
  scope :counted_failures, -> { where.not(error: nil).where(key_failure: nil) }

  def answered? = error.nil? && !answer.nil?

  def candidates
    Opportunity.where(id: candidate_ids)
  end
end
