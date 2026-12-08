# What Home shows: a week strip of what is coming up and a board of Opportunities by Stage.
# Follow-ups join the week strip and the cards' next step in a later slice.
class HomePage
  CLOSED = "closed"
  COLUMNS = (Stage::OPEN + [ CLOSED ]).freeze
  DAYS = 7

  Day = Data.define(:date, :interviews) do
    def today? = date == Date.current
  end

  attr_reader :today

  def initialize(today: Date.current)
    @today = today
  end

  # Nothing is overdue until Follow-ups exist: a scheduled Interview that has passed is not one.
  def overdue
    []
  end

  def days
    by_date = week_interviews.group_by { _1.starts_at.in_time_zone.to_date }
    (today...(today + DAYS)).map { |date| Day.new(date:, interviews: by_date.fetch(date, [])) }
  end

  # Each column with its Opportunities: soonest next Interview first, then the most recent.
  def columns
    grouped = opportunities.group_by { Stage.open?(_1.stage) ? _1.stage : CLOSED }
    COLUMNS.index_with { |column| sort(grouped.fetch(column, [])) }
  end

  def next_interview(opportunity)
    upcoming_by_opportunity[opportunity.id]&.first
  end

  private

  def opportunities
    @opportunities ||= Opportunity.unmerged.includes(:company, :agency).to_a
  end

  def upcoming_by_opportunity
    @upcoming_by_opportunity ||= Interview.upcoming.where(opportunity_id: opportunities.map(&:id))
                                          .group_by(&:opportunity_id)
  end

  def week_interviews
    range = today.in_time_zone...(today + DAYS).in_time_zone
    Interview.scheduled.where(starts_at: range).joins(:opportunity).merge(Opportunity.unmerged)
             .includes(opportunity: [ :company, :agency ]).order(:starts_at)
  end

  def sort(list)
    list.sort_by do |opportunity|
      interview = next_interview(opportunity)
      [ interview ? 0 : 1, interview&.starts_at.to_i, -opportunity.created_at.to_i, -opportunity.id ]
    end
  end
end
