# Processes one Email that waits: the main extraction call for an incoming one, the sent-mail call
# for one of the owner's sent messages, then the Follow-up rules (EmailProcessing).
#
# Runs on the extraction queue, which Sidekiq works one job at a time (config/initializers/sidekiq.rb).
# Emails are queued oldest first, so each one is read after the mail before it has been applied:
# a reschedule finds the Interview its first invite made, and a reply finds the Opportunity its
# thread started. Run side by side, they each started their own.
class ExtractEmailJob < ApplicationJob
  QUEUE = "extraction"

  queue_as QUEUE

  def perform(email)
    EmailProcessing.new.process(email)
  end
end
