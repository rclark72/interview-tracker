require "concurrent"

# The 15-minute poll (spec section 5). It runs inside the Sidekiq process, only when
# SYNC_SCHEDULE is on: by default in the main checkout and never in a linked git worktree
# (bin/branch's, Claude Code's or any other), so only one checkout polls the Inboxes. The first
# tick fires at startup, which runs the 2-month backfill for any Inbox that hasn't had one.
module SyncSchedule
  INTERVAL = 15 * 60 # seconds

  module_function

  def enabled?(root:, env: ENV)
    EnvFlag.enabled?("SYNC_SCHEDULE", default: !BranchWorktree.linked?(root), env:)
  end

  # Calls enqueue now and then every interval, on a background thread. Returns the running
  # timer (stop it with #shutdown), or nil when the schedule is off.
  def start(enabled:, interval: INTERVAL, &enqueue)
    return nil unless enabled

    Concurrent::TimerTask.new(execution_interval: interval, run_now: true) { enqueue.call }.tap(&:execute)
  end
end
