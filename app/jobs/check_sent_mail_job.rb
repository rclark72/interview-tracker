# Runs the narrow sent-mail call for one of the owner's sent messages and one Opportunity with an
# open Deadline, closing the Deadlines it reports done (SentMailDeadlines).
class CheckSentMailJob < ApplicationJob
  queue_as :default

  def perform(email, opportunity)
    return unless SentMailDeadlines.pending.include?([ email, opportunity ])

    SentMailDeadlines.check(email, opportunity)
  end
end
