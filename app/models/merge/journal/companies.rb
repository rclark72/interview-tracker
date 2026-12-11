# A Merge of two Companies: nothing more to record than the rows that moved.
class Merge::Journal::Companies < Merge::Journal
  # The merged Company may now have other domains, so its Company profile is looked up again. A
  # Company merge isn't a Company change: no Contact is searched again, but one the kept Company's
  # LinkedIn page makes due a search is searched as usual (contact profiles spec, section 4).
  def queue_after_merge
    @kept.look_up_profile_later
    Contact.where(id: @data["rows"].fetch("contacts", [])).find_each { LinkedinSearch.start_if_due(_1) }
  end

  # The kept Company's profile is looked up again for the domains it has left.
  def queue_after_undo
    @kept.look_up_profile_later
  end
end
