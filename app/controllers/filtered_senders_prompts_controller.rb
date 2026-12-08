# Dismisses the once-only prompt to skim the filtered senders.
class FilteredSendersPromptsController < ApplicationController
  def destroy
    Inbox.senders_prompted!
    redirect_back_or_to root_path
  end
end
