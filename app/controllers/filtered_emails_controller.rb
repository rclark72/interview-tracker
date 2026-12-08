# The Filtered emails page: what the prefilter stopped, by sender, with "Check this email" to send
# one on to the LLM by hand.
class FilteredEmailsController < ApplicationController
  before_action :not_available_in_demo, only: :send_on

  def index
    Inbox.senders_prompted!
    @senders = FilteredSender.all
  end

  def send_on
    email = Email.filtered.find(params[:id])
    SendOnFilteredEmailJob.perform_later(email)
    # The Opportunity page offers it too, for a Filtered email inside one of its Conversations.
    redirect_back_or_to filtered_emails_path, notice: "Fetching “#{email.subject.presence || "(no subject)"}” and sending it to the LLM."
  end
end
