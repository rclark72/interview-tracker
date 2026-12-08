# The Opportunity page's timeline, newest first: its Emails, Stage changes and Interviews.
# Closed Follow-ups join it with the Follow-ups slice.
class OpportunityTimeline
  Entry = Data.define(:at, :kind, :item)

  def initialize(opportunity)
    @opportunity = opportunity
  end

  def entries
    emails = @opportunity.emails.map { Entry.new(at: _1.sent_at, kind: :email, item: _1) }
    stages = @opportunity.stage_changes.map { Entry.new(at: _1.changed_at, kind: :stage, item: _1) }
    interviews = @opportunity.interviews.map { Entry.new(at: _1.starts_at || _1.created_at, kind: :interview, item: _1) }
    (emails + stages + interviews).sort_by(&:at).reverse
  end
end
