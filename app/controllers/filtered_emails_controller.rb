# The Filtered emails page: what the prefilter stopped, by sender, with "Check this email" to send
# one on to the LLM by hand.
class FilteredEmailsController < ApplicationController
  def index
    Setting.current.filtered_senders_prompted! if Inbox.backfilled.exists?
    @senders = FilteredSender.all
  end

  def send_on
    email = Email.filtered.find(params[:id])
    SendOnFilteredEmailJob.perform_later(email)
    redirect_to filtered_emails_path, notice: "Fetching “#{email.subject.presence || "(no subject)"}” and sending it to the LLM."
  end
end
