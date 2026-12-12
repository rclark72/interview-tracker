# A Merge of two Companies: nothing more to record than the rows that moved, but more to queue.
class Merge::Journal::Companies < Merge::Journal
  # The merged Company may now have other domains, so its Company profile is looked up again,
  # once an LLM key is saved, as for a new Company (onboarding spec, section 8): before that,
  # nothing is stored, and saving a key looks up every Company with none
  # (CompanyProfile.look_up_missing_later). A Company merge isn't a Company change: no Contact is
  # searched again, but one the kept Company's LinkedIn page makes due a search is searched as
  # usual (contact profiles spec, section 4).
  def queue_after_merge
    super
    look_up_again
    moved_contacts.find_each { LinkedinSearch.start_if_due(_1) }
  end

  # The kept Company's profile is looked up again for the domains it has left.
  def queue_after_undo
    super
    look_up_again
  end

  private

  def look_up_again = (@kept.look_up_profile_later if LlmKey.in_use.saved?)
end
