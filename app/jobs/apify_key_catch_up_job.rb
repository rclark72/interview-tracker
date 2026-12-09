# Catches up once the Apify key passes a test (docs/contact-profiles-spec.md section 9), as
# LlmKeyCatchUpJob does for the LLM key: what was refused because of the key runs again, in this
# order: the Owner profile, then the Contact profile lookups, then the searches for Possible matches.
# A lookup that found no profile, or couldn't reach LinkedIn, is left alone. After a first key (or
# one added after the last was removed) everyone who would have been searched on their own had a key
# been there is searched too (LinkedinSearch.start_if_due): Contacts on a proposed Interview, or a
# scheduled one still ahead, of an open Opportunity, its hiring managers, and everyone taking part in
# an Opportunity at Interviewing (section 4); and the lookups and searches the last key left under
# way when it was removed run now. It is queued once for each test that passes (ApifyKey#test!), and
# checks the key again when it runs: one failing again since catches up on nothing. Nothing catches up in the Demo, which never calls Apify (section 11).
class ApifyKeyCatchUpJob < ApplicationJob
  queue_as :default

  def perform
    key = ApifyKey.new
    # In the Demo this stops before searched_everyone!, so a first key saved there stays due its
    # search of everyone (Demo.kept_settings keeps that): it runs at the key's first passing test
    # after Set it up for real, when there are real Contacts to search, not demo ones.
    return unless key.works? && Demo.allows?(:look_up_on_linkedin)

    first_key = key.search_everyone_due?
    to_look_up(OwnerProfile, first_key).find_each(&:look_up_again!)
    to_look_up(ContactProfile, first_key).find_each(&:look_up_again!)
    to_search(first_key).includes(:contact).find_each { LinkedinSearch.start!(_1.contact) }
    search_everyone(key) if first_key
  end

  private

  # Those that waited for the key, and after a first key those left under way by the last one.
  def to_look_up(profiles, first_key)
    first_key ? profiles.waiting_for_key.or(profiles.looking_up) : profiles.waiting_for_key
  end

  def to_search(first_key)
    return LinkedinSearch.waiting_for_key unless first_key

    LinkedinSearch.waiting_for_key.or(LinkedinSearch.searching.where.not(contact_id: ContactProfile.select(:contact_id)))
  end

  def search_everyone(key)
    on_interviews = InterviewContact.where(interview: Interview.ahead_on_open_opportunities).select(:contact_id)
    hiring_managers = Participant.hiring_manager.joins(:opportunity).merge(Opportunity.open_stage.unmerged).select(:contact_id)
    interviewing = Contact.on_interviewing_opportunities.select(:id)
    Contact.at_company.where(id: on_interviews).or(Contact.at_company.where(id: hiring_managers))
           .or(Contact.at_company.where(id: interviewing))
           .find_each { LinkedinSearch.start_if_due(_1) }
    key.searched_everyone!
  end
end
