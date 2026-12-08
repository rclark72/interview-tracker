# Processes one Email that waits: the main extraction call for an incoming one, the sent-mail call
# for one of the owner's sent messages, then the Follow-up rules (EmailProcessing).
#
# Runs on the extraction queue, which Sidekiq works one job at a time (config/initializers/sidekiq.rb).
# Emails are queued oldest first, so each one is read after the mail before it has been applied:
# a reschedule finds the Interview its first invite made, and a reply finds the Opportunity its
# thread started. Run side by side, they each started their own.
#
# Does nothing while extraction is paused (Setting#extraction_paused?): once one call finds the key
# wrong or out of credits, the Emails queued behind it make no LLM call and stay waiting.
# Nothing is extracted while the Demo runs either.
class ExtractEmailJob < ApplicationJob
  QUEUE = "extraction"

  queue_as QUEUE

  def perform(email)
    return if Setting.current.extraction_paused?

    EmailProcessing.new.process(email)
  end
end
