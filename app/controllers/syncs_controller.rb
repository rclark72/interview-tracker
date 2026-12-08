# "Sync now": queues a poll of every Inbox that can be read. It works in branch worktrees too,
# where the scheduled poll is off, and writes only to that checkout's database. No mail is read
# until setup finishes (Inbox.to_poll), and none in the Demo.
class SyncsController < ApplicationController
  def create
    if !Demo.allows?(:sync)
      redirect_back_or_to root_path, status: :see_other, alert: "Nothing syncs in the Demo."
    elsif !Setting.current.setup_finished?
      redirect_back_or_to root_path, status: :see_other, alert: "No mail is read until you finish setting up."
    elsif Inbox.to_poll.exists?
      SyncInboxesJob.perform_later
      redirect_back_or_to root_path, status: :see_other, notice: "Sync started. New mail shows up as it's read."
    else
      redirect_back_or_to root_path, status: :see_other, alert: "No Inbox can be read yet. Save an app password in Settings."
    end
  end
end
