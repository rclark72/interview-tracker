# The Opportunity page's Stage stepper: the open Stages in order, each with the date it was
# reached, the Interviews as dots (phone screens under Screening, every other kind under
# Interviewing), and a closing marker when the Opportunity ended Rejected, Withdrawn or Ghosted.
class StageStepper
  Step = Data.define(:stage, :state, :reached_at, :interviews) do
    def end? = state == :end
  end

  def initialize(opportunity)
    @opportunity = opportunity
  end

  def steps
    current = current_index
    open = Stage::OPEN.each_with_index.map do |stage, index|
      state = if index < current || (index == current && !@opportunity.open?) then :past
      elsif index == current then :now
      else :future
      end
      Step.new(stage:, state:, reached_at: reached_at[stage],
               interviews: interviews_by_stage.fetch(stage, []))
    end
    return open if @opportunity.open?

    open + [ Step.new(stage: @opportunity.stage, state: :end, reached_at: reached_at[@opportunity.stage], interviews: []) ]
  end

  private

  # The open Stage it is at, or for a closed Opportunity the furthest open Stage it reached.
  def current_index
    return Stage::OPEN.index(@opportunity.stage) if @opportunity.open?

    reached_at.keys.filter_map { Stage::OPEN.index(_1) }.max || 0
  end

  # A phone screen belongs to Screening wherever the Opportunity stands; every other kind to
  # Interviewing.
  def interviews_by_stage
    @interviews_by_stage ||= @opportunity.interviews_in_order.group_by { _1.phone_screen? ? "screening" : "interviewing" }
  end

  # When each Stage was last reached.
  def reached_at
    @reached_at ||= @opportunity.stage_changes.each_with_object({}) { |change, dates| dates[change.to_stage] = change.changed_at }
  end
end
