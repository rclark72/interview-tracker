# Runs the main extraction call for one Email and hands an answer to the applier.
class ExtractEmailJob < ApplicationJob
  queue_as :default

  def perform(email)
    return unless ExtractUnprocessedEmailsJob.waiting.exists?(email.id)

    extraction = ExtractionCall.main(email)
    ExtractionApplier.call(extraction) if extraction.answered?
  end
end
