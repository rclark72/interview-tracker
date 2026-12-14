# The Home page's board: one column per open Stage, then one Closed column for Rejected,
# Withdrawn and Ghosted. Merged-away Opportunities are left out.
class StageBoard
  Column = Data.define(:stage, :opportunities) do
    def closed? = stage == "closed"
  end

  def columns
    by_stage = opportunities.group_by(&:stage)
    open = Stage::OPEN.map { |stage| Column.new(stage:, opportunities: by_stage.fetch(stage, [])) }
    closed = Column.new(stage: "closed", opportunities: (Stage::FINAL + [ Stage::GHOSTED ]).flat_map { by_stage.fetch(_1, []) })
    open + [ closed ]
  end

  private

  def opportunities
    Opportunity.unmerged.includes({ company: %i[profile domains] }, :agency, :interviews, :follow_ups).order(updated_at: :desc)
  end
end
