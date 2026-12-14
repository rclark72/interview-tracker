# The Quiet period clock of one Opportunity (release one spec, section 11): when it last heard
# from the other side, and when it becomes Ghosted if nothing more is heard.
class QuietPeriod
  # The Quiet period counting down: "quiet since <date>, Ghosted on <date>". Computed, never stored.
  Countdown = Data.define(:quiet_since, :ghosted_on)

  # The countdown of every Opportunity on the Home board that is waiting on the other side, keyed by
  # id. The Opportunities come with their Interviews and Follow-ups loaded, which settle who is
  # waiting, and the clock's restarts are read in the same few queries however many there are.
  def self.countdowns(opportunities, setting: Setting.current)
    waiting = opportunities.select(&:waiting_on_the_other_side?)
    restarts = restarts_by_opportunity(waiting.map(&:id))
    waiting.to_h { [ _1.id, new(_1, setting:, restarts: restarts.fetch(_1.id, [])).countdown ] }.compact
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

  # restarts: the clock's restarts when already read (restarts_by_opportunity), else read here.
  def initialize(opportunity, setting: Setting.current, restarts: nil)
    @opportunity = opportunity
    @length = setting.quiet_period_length(opportunity.stage)
    @restarts = restarts
  end

  # While the owner owes a reply or has a Deadline, the clock waits. Reads loaded Follow-ups when
  # they are loaded.
  def paused?
    follow_ups = @opportunity.follow_ups
    follow_ups.loaded? ? follow_ups.any? { _1.open? && _1.ask? } : follow_ups.open.asks.exists?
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

  # The Quiet period counting down, or nil while the Opportunity isn't waiting on the other side
  # (Opportunity#waiting_on_the_other_side?) or the clock isn't running.
  def countdown
    return unless @opportunity.waiting_on_the_other_side? && quiet_since

    Countdown.new(quiet_since: quiet_since.to_date, ghosted_on: runs_out_at.to_date)
  end

  private

  def restarts
    @restarts ||= self.class.restarts_by_opportunity([ @opportunity.id ]).fetch(@opportunity.id, [])
  end
end
