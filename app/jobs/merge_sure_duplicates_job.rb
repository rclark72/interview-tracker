# Runs the one-time pass that checks the records already in the tracker against the rules every
# Merge now follows, and merges the sure ones, each with a Flag (ExistingDuplicates;
# docs/adr/0004-every-merge-automatic-and-undoable.md). The migration that shipped those rules only
# marked it due (AddSureDuplicatesDueToSettings), since bin/setup migrates before Redis starts and
# each Merge queues jobs; it is queued when Sidekiq starts (config/initializers/sidekiq.rb) and
# runs once. It stays due until it has finished, so a failed run is retried.
#
# Runs on the extraction queue, one job at a time with extraction, so no Email is being applied
# while the pass merges.
class MergeSureDuplicatesJob < ApplicationJob
  queue_as ExtractEmailJob::QUEUE

  def self.queue_if_due
    perform_later if Setting.current.sure_duplicates_due?
  end

  def perform
    setting = Setting.current
    return unless setting.sure_duplicates_due?

    ExistingDuplicates.merge_sure_ones!
    setting.update!(sure_duplicates_due: false)
  end
end
