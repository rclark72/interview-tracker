# The Quiet period clock of one Opportunity (release one spec, section 11): when it last heard
# from the other side, and when it becomes Ghosted if nothing more is heard.
class QuietPeriod
  # The owner's open asks that pause the clock. When the last one closes, the clock restarts then.
  PAUSING_KINDS = %w[reply_owed deadline].freeze
  # The backfill rule closes asks from old mail that lapsed long ago, at whatever time the sync ran.
  # That close says nothing about when the other side was last heard from, so it restarts nothing.
  BOOKKEEPING_CLOSES = %w[stale_backfill].freeze

  # The Quiet period counting down: "quiet since <date>, Ghosted on <date>". Computed, never stored.
  Countdown = Data.define(:quiet_since, :ghosted_on)

  def initialize(opportunity, setting: Setting.current)
    @opportunity = opportunity
    @length = setting.quiet_period_length(opportunity.stage)
  end

  # While the owner owes a reply or has a Deadline, the clock waits.
  def paused?
    open_follow_up_kinds.intersect?(PAUSING_KINDS)
  end

  # When the clock last restarted, or nil when it isn't running: at a Stage that never becomes
  # Ghosted, or while paused.
  def quiet_since
    return @quiet_since if defined?(@quiet_since)

    @quiet_since = (restarts.compact.max unless @length.nil? || paused?)
  end

  # When the Opportunity becomes Ghosted, or nil when the clock isn't running.
  def runs_out_at
    quiet_since && quiet_since + @length
  end

  def run_out?(now)
    runs_out_at.present? && runs_out_at <= now
  end

  # The Quiet period counting down at a moment, or nil while the Opportunity isn't waiting on the
  # other side: the clock isn't running, the owner has any open Follow-up, or a scheduled Interview
  # is still ahead.
  def countdown(now)
    return if quiet_since.nil? || open_follow_up_kinds.any?
    return if @opportunity.interviews.scheduled.where(starts_at: now..).exists?

    Countdown.new(quiet_since: quiet_since.to_date, ghosted_on: runs_out_at.to_date)
  end

  private

  def open_follow_up_kinds
    @open_follow_up_kinds ||= @opportunity.follow_ups.open.distinct.pluck(:kind)
  end

  # Every moment the clock starts or restarts: the Opportunity's start, incoming related Emails,
  # hand Stage changes, Interviews that take place (from their time) and the end of a pause. A
  # scheduled Interview still ahead holds the clock off until it has taken place. Proposed and
  # cancelled Interviews, the owner's sent mail and the backfill rule's closes don't count.
  def restarts
    [
      @opportunity.stage_changes.where(from_stage: nil).minimum(:changed_at),
      @opportunity.emails.incoming.maximum(:sent_at),
      @opportunity.stage_changes.by_hand.maximum(:changed_at),
      @opportunity.interviews.where(status: %i[scheduled done]).maximum(:starts_at),
      @opportunity.follow_ups.closed.where(kind: PAUSING_KINDS).where.not(closed_reason: BOOKKEEPING_CLOSES)
                  .maximum(:closed_at)
    ]
  end
end
