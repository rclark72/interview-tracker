# The Home page's coming week (release one spec, section 12): an Overdue column with the open
# Follow-ups due before today, then today and the six days after it, each with its scheduled
# Interviews and the open Follow-ups due that day. Merged-away Opportunities are left out.
class WeekStrip
  LENGTH = 7

  Day = Data.define(:date, :interviews, :follow_ups) do
    def today? = date == Date.current
  end

  def initialize(today: Date.current)
    @today = today
  end

  # Open Follow-ups due before today, the oldest first.
  def overdue
    follow_ups.where(due_on: ...@today).to_a
  end

  def days
    interviews_by_date = interviews.group_by { _1.starts_at.to_date }
    follow_ups_by_date = follow_ups.where(due_on: dates).group_by(&:due_on)
    dates.map do |date|
      Day.new(date:, interviews: interviews_by_date.fetch(date, []), follow_ups: follow_ups_by_date.fetch(date, []))
    end
  end

  private

  def dates
    @today...(@today + LENGTH)
  end

  def interviews
    Interview.scheduled
      .where(starts_at: dates.first.beginning_of_day..dates.last.end_of_day)
      .joins(:opportunity).merge(Opportunity.unmerged)
      .includes(opportunity: [ :company, :agency ])
      .order(:starts_at)
  end

  def follow_ups
    FollowUp.open
      .joins(:opportunity).merge(Opportunity.unmerged)
      .includes(opportunity: [ :company, :agency ])
      .order(:due_on, :id)
  end
end
