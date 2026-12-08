# The Home page's coming week: an Overdue column, then today and the six days after it, each
# with its scheduled Interviews. Follow-ups join the days and fill Overdue in a later slice.
class WeekStrip
  LENGTH = 7

  Day = Data.define(:date, :interviews) do
    def today? = date == Date.current
  end

  def initialize(today: Date.current)
    @today = today
  end

  def overdue
    []
  end

  def days
    by_date = interviews.group_by { _1.starts_at.to_date }
    dates.map { |date| Day.new(date:, interviews: by_date.fetch(date, [])) }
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
end
