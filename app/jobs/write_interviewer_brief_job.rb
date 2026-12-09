# Writes one Interviewer brief (InterviewerBriefWriter; docs/contact-profiles-spec.md section 7),
# as LookUpWebFindingsJob looks up web findings. The LLM key in use is checked again first: with
# no key saved, or while it is failing, the brief waits with no call ("LLM key failing"), and
# catches up once the key passes a test (LlmKeyCatchUpJob). A call refused because of the key
# has marked it failing (LlmKey.refused!), and the brief waits too. Anything else is tried a few
# more times, then the brief failed. What it said before shows meanwhile. Never in the Demo
# (section 11): one queued before the Demo started is not written at all. When the owner said
# "Not them" first, the brief is gone and it finishes quietly.
class WriteInterviewerBriefJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError

  retry_on LlmClient::Failed, InterviewerBriefWriter::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, _error|
    brief = job.arguments.first
    brief.update!(status: :failed) if InterviewerBrief.exists?(brief.id)
  end

  def perform(brief)
    return brief.update!(status: nil) unless Demo.allows?(:write_briefs)
    return if brief.held_back!(LlmKey.in_use.refusal(:extraction))

    InterviewerBriefWriter.call(brief)
  rescue LlmClient::Failed => failure
    # Any other failure, or a refusal of a key replaced since, is tried again.
    raise unless failure.blamed?

    brief.held_back!(failure.refusal)
  end
end
