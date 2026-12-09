# A short read for the owner on one Contact of one Interview (Glossary: Interviewer brief;
# docs/contact-profiles-spec.md section 7), written by InterviewerBriefWriter from that Contact's
# Contact profile, which it is built from and deleted with ("Not them"). One per Interview per
# Contact.
#
# Its content is the answer, kept as JSON: who_they_are (lines), talent_acquisition, and
# common_ground, likely_to_probe and openers as bullets ({ "text", "url" }, the url only for a
# bullet based on a web finding). common_ground is nil when it was written without an Owner
# profile, and empty when the two share nothing. model and written_at say who wrote it and when.
class InterviewerBrief < ApplicationRecord
  # writing: queued or under way, what it said before still shown. written. waiting_for_key while
  # no LLM key is saved or it is failing ("LLM key failing"; LlmKeyCatchUpJob). failed after its
  # last try. nil when none is being written, as in the Demo (section 11).
  STATUSES = { writing: "writing", written: "written", waiting_for_key: "waiting_for_key", failed: "failed" }.freeze
  # What a refusal of the LLM key in use (LlmKey#refusal, LlmClient::Failed#refusal) does to it.
  HELD_BACK = { not_saved: :waiting_for_key, failing: :waiting_for_key }.freeze

  belongs_to :interview
  belongs_to :contact_profile

  enum :status, STATUSES, validate: { allow_nil: true }

  validates :contact_profile_id, uniqueness: { scope: :interview_id }

  # Those on proposed or scheduled Interviews: done and cancelled ones keep theirs as they were.
  scope :on_open_interviews, -> { joins(:interview).merge(Interview.open_status) }

  # Writes profile's brief for interview in the background, a new one or again (section 7): it says
  # "Writing the brief" meanwhile, over what it said before. Not in the Demo (section 11).
  def self.write_later(interview, profile)
    return unless Demo.allows?(:write_briefs)

    find_or_create_by!(interview:, contact_profile: profile).write_later
  end

  # Writes it again in the background: Rewrite, a profile looked up again, or the key catching up.
  def write_later
    return unless Demo.allows?(:write_briefs)

    update!(status: :writing)
    WriteInterviewerBriefJob.perform_later(self)
  end

  def who_they_are = Array(content.to_h["who_they_are"])
  def talent_acquisition? = content.to_h["talent_acquisition"] == true
  def common_ground = content.to_h["common_ground"]
  def without_owner_profile? = content.present? && common_ground.nil?
  def likely_to_probe = Array(content.to_h["likely_to_probe"])
  def openers = Array(content.to_h["openers"])

  # Whether a brief has been written, so what it says shows, whatever is happening now.
  def shows_content? = content.present?

  # Holds it back, with no call, for refusal (HELD_BACK): it waits for the key. Returns nil when
  # there is no refusal.
  def held_back!(refusal)
    update!(status: HELD_BACK.fetch(refusal)) if refusal
  end
end
