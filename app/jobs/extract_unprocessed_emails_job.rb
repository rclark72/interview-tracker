# Queues the main extraction call for every incoming Email that passed the prefilter and still
# waits: unprocessed, with its source fetched, and with no answer yet from the model and prompt in
# use. With no key for the model in use, Emails wait until one is saved. An Email whose calls
# keep failing is left alone after MAX_FAILURES, until the model or prompt changes.
class ExtractUnprocessedEmailsJob < ApplicationJob
  MAX_FAILURES = 3

  queue_as :default

  def self.waiting(setting: Setting.current)
    current = Extraction.main.where(model: setting.llm_model, prompt_version: Extraction::Prompt::VERSION)
    gave_up = current.where.not(error: nil).group(:email_id).having("COUNT(*) >= ?", MAX_FAILURES).select(:email_id)

    Email.incoming.unprocessed.where.not(raw_source: nil)
         .where.not(id: current.answered.select(:email_id))
         .where.not(id: gave_up)
  end

  def perform
    return unless Setting.current.llm_ready?

    self.class.waiting.order(:sent_at).each { |email| ExtractEmailJob.perform_later(email) }
  end
end
