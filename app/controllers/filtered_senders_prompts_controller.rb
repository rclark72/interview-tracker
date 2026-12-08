# Dismisses the once-only prompt to skim the filtered senders.
class FilteredSendersPromptsController < ApplicationController
  def destroy
    Setting.current.filtered_senders_prompted!
    redirect_back_or_to root_path
  end
end
