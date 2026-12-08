# Runs the main extraction call for one Email and hands an answer to the applier, then runs the
# Follow-up rules, so a new Reply owed meets a reply the owner already sent.
class ExtractEmailJob < ApplicationJob
  queue_as :default

  def perform(email)
    return unless ExtractUnprocessedEmailsJob.waiting.exists?(email.id)

    extraction = ExtractionCall.main(email)
    return unless extraction.answered?

    ExtractionApplier.call(extraction)
    FollowUpSweep.call
  end
end
