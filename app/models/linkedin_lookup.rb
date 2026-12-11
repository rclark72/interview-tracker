# Whether someone may be looked up or searched on LinkedIn now, through Apify (docs/contact-profiles-
# spec.md sections 4, 9 and 11; ADR 0003): the one place that puts together the Apify key
# (KeyStatus), the Demo and who the person is. Contact profiles, Possible match searches and the
# Owner profile all ask here, when they are queued and again when their job runs, as are the pages
# and the catch-up.
#
# The answer for a call (refusal): nil to go ahead; :never for an Agency recruiter, who is never
# looked up, though a Contact profile and briefs they already have stay and show, and for a Contact
# merged away, whose search stays with them only for Undo; :demo, as the
# Demo never calls Apify; or the Apify key's own refusal, :not_saved (nothing queues, and it runs
# once a new key passes its test) or :failing (it waits for the key, with no call). Look up again
# is for anyone but an Agency recruiter; searching and pasting are only for those eligible
# (section 4's population), which decides too who is searched on their own.
module LinkedinLookup
  module_function

  # Why a call for contact (nil for the Owner profile) can't be made now, or nil when it can.
  def refusal(contact = nil)
    return :never if contact && never?(contact)
    return :demo unless Demo.allows?(:look_up_on_linkedin)

    ApifyKey.new.refusal(:look_up)
  end

  # Agency recruiters are never looked up (ADR 0003), nor is anyone merged away.
  def never?(contact) = contact.employer_type == "Agency" || contact.merged_into_id.present?

  # Whether contact can be searched for, or have a URL pasted: someone at a Company on a proposed or
  # scheduled Interview, with the hiring manager part on an open Opportunity, or taking part in an
  # Opportunity at Interviewing in any part (section 4), once an Apify key is saved, outside the
  # Demo.
  def eligible?(contact) = ApifyKey.saved? && Demo.allows?(:look_up_on_linkedin) && eligible_ids([ contact ]).include?(contact.id)

  # The ids of those of contacts in section 4's population, in three queries, for a page that shows
  # many people. Leaves the Apify key and the Demo to the caller.
  def eligible_ids(contacts)
    at_company = Contact.at_company.where(id: contacts)
    on_interview = at_company.joins(:interviews).merge(Interview.open_status)
    hiring_managers = at_company.joins(participants: :opportunity).merge(Participant.hiring_manager)
                                .merge(Opportunity.open_stage.unmerged)
    interviewing = at_company.merge(Contact.on_interviewing_opportunities)
    on_interview.distinct.pluck(:id).to_set | hiring_managers.distinct.pluck(:id) | interviewing.pluck(:id)
  end

  # Whether contact's Contact profile, or with no contact the Owner profile, can be looked up again:
  # anyone but an Agency recruiter, once an Apify key is saved. Being on an open Interview doesn't
  # count here: that only decides who is searched on their own.
  def look_up_again?(contact = nil) = ApifyKey.saved? && !(contact && never?(contact))

  # Those a first Apify key searches for (section 9): section 4's population, but for Interviews
  # still ahead, as closed Opportunities and past Interviews are skipped, except at Interviewing.
  # LinkedinSearch.start_if_due decides then who is due a search.
  def first_key_contacts
    on_interviews = InterviewContact.where(interview: Interview.ahead_on_open_opportunities).select(:contact_id)
    hiring_managers = Participant.hiring_manager.joins(:opportunity).merge(Opportunity.open_stage.unmerged).select(:contact_id)
    interviewing = Contact.on_interviewing_opportunities.select(:id)
    Contact.at_company.where(id: on_interviews).or(Contact.at_company.where(id: hiring_managers))
           .or(Contact.at_company.where(id: interviewing))
  end

  # Those of records (Contact profiles or searches) that are not an Agency recruiter's, nor a
  # Contact's merged away.
  def not_never(records)
    records.where.not(contact_id: Contact.where(employer_type: "Agency").or(Contact.where.not(merged_into_id: nil)).select(:id))
  end

  # Queues record's lookup or search on job, or holds it back: while the Apify key is failing it
  # waits for the key; with no key saved or in the Demo nothing queues; for an Agency recruiter it
  # stops, back to what it showed before (stopped!). record is a LinkedinProfile or a
  # LinkedinSearch.
  def queue(record, job)
    case (refused = refusal(record.try(:contact)))
    when nil then job.perform_later(record)
    when :failing then record.held_back!(refused, ApifyKey.new)
    when :never then record.stopped!
    end
  end

  # Runs record's call (the block) when its job runs, asking again, as it may have changed since it
  # was queued: in the Demo nothing runs; for someone who has become an Agency recruiter it stops,
  # back to what it showed before (stopped!); otherwise the call is made through the Apify key
  # (KeyStatus#use), which holds it back while the key can't be used.
  def run(record, &call)
    case refusal(record.try(:contact))
    when :demo then nil
    when :never then record.stopped!
    else ApifyKey.new.use(:look_up, hold_back: record.method(:held_back!), &call)
    end
  end
end
