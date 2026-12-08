# Moves every Opportunity whose Quiet period has run out to Ghosted, dated when it ran out, with a
# Flag for the owner to confirm or undo (release one spec, section 11). Safe to run any number of
# times; runs after every poll.
#
# Moves made during the first backfill are not Flagged: those whose Quiet period ran out on or
# before the moment the first Inbox to finish its backfill finished it, or while no Inbox has
# finished one. They come from old mail the owner already knows went quiet. An Inbox added later
# doesn't move that moment.
class QuietPeriodSweep
  def self.call(now: Time.current)
    new(now).call
  end

  # A clock can only be known to have run out up to the oldest Email still waiting for extraction:
  # that Email may restart it. The poll runs this before the mail it just read is extracted, and an
  # Opportunity found in the backfill waits for the rest of its backfilled mail.
  def initialize(now)
    @now = [ now, ExtractUnprocessedEmailsJob.waiting.minimum(:sent_at) ].compact.min
    @setting = Setting.current
    @first_backfill_finished_at = Inbox.minimum(:backfilled_at)
  end

  def call
    Opportunity.unmerged.where(stage: Stage::CAN_GO_QUIET).find_each do |opportunity|
      clock = QuietPeriod.new(opportunity, setting: @setting)
      ghost(opportunity, at: clock.runs_out_at) if clock.run_out?(@now)
    end
  end

  private

  def ghost(opportunity, at:)
    ApplicationRecord.transaction do
      change = opportunity.ghost!(at:)
      flag(opportunity, change) unless during_first_backfill?(at)
    end
  end

  def during_first_backfill?(ran_out_at)
    @first_backfill_finished_at.nil? || ran_out_at <= @first_backfill_finished_at
  end

  def flag(opportunity, change)
    Flag.create!(record: opportunity, reason: :quiet_period, change_kind: :stage, field_name: "stage",
                 before_value: change.from_stage, after_value: change.to_stage)
  end
end
