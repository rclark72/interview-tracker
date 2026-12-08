# Processes one Email that waits: the main extraction call for an incoming one, the sent-mail call
# for one of the owner's sent messages, then the Follow-up rules (EmailProcessing).
class ExtractEmailJob < ApplicationJob
  queue_as :default

  def perform(email)
    EmailProcessing.new.process(email)
  end
end
