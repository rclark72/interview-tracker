# Sends a Filtered email on to the LLM by hand: fetches its body, marks it as passed by hand and
# runs the main extraction call. If the body can't be fetched the Email stays filtered. With no
# key, or while the key is failing, it waits as unprocessed like any other Email.
class SendOnFilteredEmailJob < ApplicationJob
  RULE = "by_hand".freeze

  queue_as :default

  def perform(email, sources: EmailSources.new)
    # Send on never runs in the Demo (onboarding spec, section 8): fetching the body would log in
    # to the made-up Inbox's mail server, and extracting it would call the LLM.
    return if Setting.current.demo_loaded? || !email.filtered?

    stopped_by = email.prefilter_rule
    email.update!(processing_state: :unprocessed, prefilter_rule: RULE)
    begin
      fetched = sources.fetch([ email ]).any?
    rescue StandardError
      email.update!(processing_state: :filtered, prefilter_rule: stopped_by, raw_source: nil)
      raise
    end
    return email.update!(processing_state: :filtered, prefilter_rule: stopped_by) unless fetched

    ExtractEmailJob.perform_later(email) if Setting.current.extraction_runs?
  end
end
