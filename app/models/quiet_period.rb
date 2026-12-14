# The Quiet period clock of one Opportunity (release one spec, section 11): when it last heard
# from the other side, and when it becomes Ghosted if nothing more is heard.
class QuietPeriod
  # The Quiet period counting down: "quiet since <date>, Ghosted on <date>". Computed, never stored.
  Countdown = Data.define(:quiet_since, :ghosted_on)

  # The countdown of every Opportunity on the Home board that is waiting on them, keyed by id. The
  # Opportunities come with their Interviews and Follow-ups loaded, which settle who is waiting, and
  # the clock's restarts are read in the same few queries however many Opportunities there are.
  def self.countdowns(opportunities, setting: Setting.current)
    waiting = opportunities.select(&:waiting_on_them?)
    restarts = restarts_by_opportunity(waiting.map(&:id))
    waiting.each_with_object({}) do |opportunity, countdowns|
      length = setting.quiet_period_length(opportunity.stage)
      quiet_since = restarts.fetch(opportunity.id, []).max
      next if length.nil? || quiet_since.nil?

      countdowns[opportunity.id] = Countdown.new(quiet_since: quiet_since.to_date, ghosted_on: (quiet_since + length).to_date)
    end
  end

  # Every moment each Opportunity's clock starts or restarts: its start, incoming related Emails,
  # hand Stage changes, Interviews that take place (from their time) and the end of a pause. A
  # scheduled Interview still ahead holds the clock off until it has taken place. Proposed and
  # cancelled Interviews, the owner's sent mail and asks closed by no event don't count.
  def self.restarts_by_opportunity(ids)
    [
      StageChange.where(opportunity_id: ids, from_stage: nil).group(:opportunity_id).minimum(:changed_at),
      Email.incoming.joins(:opportunity_emails).where(opportunity_emails: { opportunity_id: ids })
           .group("opportunity_emails.opportunity_id").maximum(:sent_at),
      StageChange.by_hand.where(opportunity_id: ids).group(:opportunity_id).maximum(:changed_at),
      Interview.where(opportunity_id: ids, status: %i[scheduled done]).group(:opportunity_id).maximum(:starts_at),
      FollowUp.asks.closed_by_events.where(opportunity_id: ids).group(:opportunity_id).maximum(:closed_at)
    ].each_with_object({}) do |times, restarts|
      times.each { |id, time| (restarts[id] ||= []) << time if time }
    end
  end

  def initialize(opportunity, setting: Setting.current)
    @opportunity = opportunity
    @length = setting.quiet_period_length(opportunity.stage)
  end

  # While the owner owes a reply or has a Deadline, the clock waits.
  def paused?
    @opportunity.follow_ups.open.asks.exists?
  end

  # When the clock last restarted, or nil when it isn't running: at a Stage that never becomes
  # Ghosted, or while paused.
  def quiet_since
    return @quiet_since if defined?(@quiet_since)

    @quiet_since = (restarts.max unless @length.nil? || paused?)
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
    return if quiet_since.nil? || @opportunity.follow_ups.open.exists?
    return if @opportunity.interviews.scheduled.where(starts_at: now..).exists?

    Countdown.new(quiet_since: quiet_since.to_date, ghosted_on: runs_out_at.to_date)
  end

  private

  def restarts
    self.class.restarts_by_opportunity([ @opportunity.id ]).fetch(@opportunity.id, [])
  end
end
