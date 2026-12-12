# A Merge of two Companies: nothing more to record than the rows that moved, but more to follow.
class Merge::Journal::Companies < Merge::Journal
  # Every Company merge, by hand or automatic, brings along the Opportunities it leaves surely the
  # same (docs/adr/0004-every-merge-automatic-and-undoable.md): each Opportunity that moved over is
  # tried against those the kept Company already had, by AutomaticMerge's rules for two at one
  # Company. Each Merge made has its own Flag and is recorded as caused by this one, so undoing this
  # one undoes them first (Merge#undo!).
  def follow_on!(merge)
    moved = moved_ids(:opportunities)
    moved.each do |id|
      opportunity = Opportunity.find_by(id:)
      next unless opportunity && AutomaticMerge.live?(opportunity)

      Opportunity.unmerged.where(company: @kept).where.not(id: moved).order(:id).find do |existing|
        AutomaticMerge.merge_if_sure!(existing, opportunity, revealed: false, caused_by: merge)
      end
    end
  end

  # The merged Company may now have other domains, so its Company profile is looked up again,
  # once an LLM key is saved, as for a new Company (Company#look_up_profile_later). A Company merge
  # isn't a Company change: no Contact is searched again, but one the kept Company's LinkedIn page
  # makes due a search is searched as usual (contact profiles spec, section 4).
  def queue_after_merge
    super
    @kept.look_up_profile_later
    moved_contacts.find_each { LinkedinSearch.start_if_due(_1) }
  end

  # The kept Company's profile is looked up again for the domains it has left.
  def queue_after_undo
    super
    @kept.look_up_profile_later
  end
end
