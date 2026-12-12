# A Merge of two Contacts, both ways (contact profiles spec, section 8). As they merge, their
# Contact profiles become one, the settled one or as ContactProfile.merge! picks, and then their
# Possible matches and searches (LinkedinSearch.merged!). Undo gives the other Contact back the
# Contact profile and search the Merge gave the kept one, or a search it dropped, and the kept one
# stops rejecting a URL only the Merge rejected.
class Merge::Journal::Contacts < Merge::Journal
  def merge_kind!(hand)
    ContactProfile.merge!(@kept, @other, picked: hand.settled_profile)
    LinkedinSearch.merged!(@kept, @other)
  end

  # The merged Contact's proposed and scheduled Interviews get fresh briefs from the Contact
  # profile kept (section 8).
  def queue_after_merge
    super
    profile = ContactProfile.find_by(contact_id: @kept.id)
    InterviewerBriefs.write_later(profile) if profile
  end

  # Both Contacts' Interviews get fresh briefs, each once: one being written already, such as one
  # put back on an Interview by Undo (InterviewerBriefs.put_on), is left to that.
  def queue_after_undo
    super
    [ @kept, @other ].each do |contact|
      profile = ContactProfile.find_by(contact_id: contact.id) or next
      InterviewerBriefs.write_later(profile, on: contact.interviews.where.not(id: profile.briefs.writing.select(:interview_id)))
    end
  end

  def other_addresses = ContactAddress.where(id: @data["rows"].fetch("addresses", [])).pluck(:address)

  private

  def record_kind_before
    @data["other_profile_id"] = ContactProfile.where(contact_id: @other.id).pick(:id)
    @data["other_search"] = LinkedinSearch.find_by(contact_id: @other.id)&.attributes
    @data["kept_rejected"] = @kept.rejected_linkedin_urls.pluck(:linkedin_url)
  end

  # The URLs the Merge itself said are not the kept Contact: a Contact profile thrown away.
  def record_kind_after
    other_rejected = @data["unique"].fetch("rejected_linkedin_urls", []).map { _1["linkedin_url"] }
    @data["rejected_added"] = @kept.rejected_linkedin_urls.pluck(:linkedin_url) - @data.delete("kept_rejected") - other_rejected
  end

  # The other Contact's Contact profile and search go back to them (restore_search), and the kept one no longer rejects a URL only because the Merge threw that Contact
  # profile away. A Contact profile thrown away stays gone, Interviewer briefs and all.
  def restore_kind
    ContactProfile.where(id: @data["other_profile_id"], contact_id: @kept.id).update_all(contact_id: @other.id)
    restore_search
    @kept.rejected_linkedin_urls.where(linkedin_url: @data["rejected_added"]).destroy_all
    [ @kept, @other ].each { _1.association(:profile).reset }
  end

  # The other Contact's search, as it was: moved back from the kept one, or made again if the Merge
  # dropped it, as it does when the kept one has a confirmed Contact profile. Merges recorded before
  # the whole search was kept have only its id, and a dropped one can't come back.
  def restore_search
    search = @data["other_search"] || { "id" => @data["other_search_id"] }
    return unless search["id"]

    moved = LinkedinSearch.where(id: search["id"], contact_id: @kept.id).update_all(contact_id: @other.id)
    return if moved.positive? || search.size == 1 || LinkedinSearch.exists?(search["id"])
    return if LinkedinSearch.exists?(contact_id: @other.id)

    LinkedinSearch.create!(search.merge("contact_id" => @other.id))
  end
end
