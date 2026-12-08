# The Quiet period clock of one Opportunity (release one spec, section 11): when it last heard
# from the other side, and when it becomes Ghosted if nothing more is heard.
class QuietPeriod
  # The owner's open asks that pause the clock. When the last one closes, the clock restarts then.
  PAUSING_KINDS = %w[reply_owed deadline].freeze

  # An open Opportunity past Prospect with nothing for the owner to do and no Interview ahead is
  # waiting on the other side: "quiet since <date>, Ghosted on <date>". Computed, never stored.
  WaitingOnThem = Data.define(:quiet_since, :ghosted_on)

  def initialize(opportunity, setting: Setting.current)
    @opportunity = opportunity
    @length = setting.quiet_period(opportunity.stage)
  end

  # While the owner owes a reply or has a Deadline, the clock waits.
  def paused?
    @opportunity.follow_ups.open.where(kind: PAUSING_KINDS).exists?
  end

  # When the clock last restarted, or nil when it isn't running: at a Stage that never becomes
  # Ghosted, or while paused.
  def quiet_since
    return if @length.nil? || paused?

    @quiet_since ||= restarts.compact.max
  end

  # When the Opportunity becomes Ghosted, or nil when the clock isn't running.
  def runs_out_at
    quiet_since && quiet_since + @length
  end

  def run_out?(now)
    runs_out_at.present? && runs_out_at <= now
  end

  # The waiting-on-them state at a moment, or nil when the Opportunity isn't waiting on them.
  def waiting_on_them(now)
    return if quiet_since.nil? || @opportunity.follow_ups.open.exists?
    return if @opportunity.interviews.scheduled.where(starts_at: now..).exists?

    WaitingOnThem.new(quiet_since: quiet_since.to_date, ghosted_on: runs_out_at.to_date)
  end

  private

  # Every moment the clock starts or restarts: the Opportunity's start, incoming related Emails,
  # hand Stage changes, Interviews that take place (from their time) and the end of a pause. A
  # scheduled Interview still ahead holds the clock off until it has taken place. Proposed and
  # cancelled Interviews and the owner's sent mail don't count.
  def restarts
    [
      @opportunity.stage_changes.where(from_stage: nil).minimum(:changed_at),
      @opportunity.emails.incoming.maximum(:sent_at),
      @opportunity.stage_changes.by_hand.maximum(:changed_at),
      @opportunity.interviews.where(status: %i[scheduled done]).maximum(:starts_at),
      @opportunity.follow_ups.closed.where(kind: PAUSING_KINDS).maximum(:closed_at)
    ]
  end
end
