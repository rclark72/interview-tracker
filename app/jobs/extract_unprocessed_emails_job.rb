# Queues every Email that waits (EmailProcessing#waiting): incoming mail that passed the prefilter
# and has no answer yet from the model and prompt in use, and the owner's sent mail related to an
# open Deadline. With no key for the model in use, Emails wait until one is saved, and while that
# key is failing they wait until a key is saved or a test passes. An Email whose calls keep failing
# is left alone after EmailProcessing::MAX_FAILURES, until the model or prompt changes.
class ExtractUnprocessedEmailsJob < ApplicationJob
  queue_as :default

  def perform
    return unless Setting.current.extraction_runs?

    EmailProcessing.new.waiting.each { ExtractEmailJob.perform_later(_1) }
  end
end
