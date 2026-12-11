# The Opportunity page's timeline, newest first: its Emails, Stage changes, Interviews and closed
# Follow-ups, the last at the time they closed, and the Merges not undone that it, its Company or
# anyone taking part in it carried on from. Companies and Contacts have no page of their own, so
# their history is on the pages of the Opportunities they are on.
class OpportunityTimeline
  Entry = Data.define(:at, :kind, :item)

  def initialize(opportunity)
    @opportunity = opportunity
  end

  def entries
    emails = @opportunity.emails.map { Entry.new(at: _1.sent_at, kind: :email, item: _1) }
    stages = @opportunity.stage_changes.map { Entry.new(at: _1.changed_at, kind: :stage, item: _1) }
    interviews = @opportunity.interviews.map { Entry.new(at: _1.starts_at || _1.created_at, kind: :interview, item: _1) }
    follow_ups = @opportunity.follow_ups.closed.includes(:closed_by_email).map { Entry.new(at: _1.closed_at, kind: :follow_up, item: _1) }
    merges = merges_kept.map { Entry.new(at: _1.created_at, kind: :merge, item: _1) }
    (emails + stages + interviews + follow_ups + merges).sort_by(&:at).reverse
  end

  private

  def merges_kept
    kept = Merge.merged.where(kept: @opportunity)
    kept = kept.or(Merge.merged.where(kept_type: "Company", kept_id: @opportunity.company_id)) if @opportunity.company_id
    kept.or(Merge.merged.where(kept_type: "Contact", kept_id: Contact.taking_part_in(Opportunity.where(id: @opportunity.id)).select(:id)))
        .includes(:other)
  end
end
