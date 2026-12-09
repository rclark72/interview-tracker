# What LinkedIn says about a Contact whose profile the owner has confirmed (Glossary: Contact
# profile; docs/contact-profiles-spec.md section 5). One per Contact, one per LinkedIn URL. Stored
# and looked up as the Owner profile is (LinkedinProfile). The owner can't edit it, only look it up
# again or say "Not them".
class ContactProfile < ApplicationRecord
  include LinkedinProfile

  belongs_to :contact

  validates :linkedin_url, uniqueness: true
  validates :contact_id, uniqueness: true

  # Whether contact can be looked up on LinkedIn: someone at a Company on a proposed or scheduled
  # Interview (section 4), once an Apify key is saved. Never someone at an Agency. Section 4 also
  # counts a hiring manager on an open Opportunity who is on no Interview; that case is left for the
  # slice that shows people outside Interviews (the Company panel's People list, section 10).
  def self.eligible?(contact) = ApifyKey.saved? && eligible_ids([ contact ]).include?(contact.id)

  # The ids of those of contacts at a Company on a proposed or scheduled Interview, in one query,
  # for a page that shows many people. Leaves the Apify key to the caller.
  def self.eligible_ids(contacts)
    Contact.at_company.where(id: contacts).joins(:interviews).merge(Interview.open_status).distinct.pluck(:id).to_set
  end

  # Confirms the pasted URL as contact's Contact profile and starts the lookup. A paste counts as
  # confirmed, even of a URL once said to be not them. A new URL clears the facts the old one
  # brought, so they never show under it. Raises Refused for anything but a LinkedIn
  # profile address, or for one already another Contact's: two Contacts never share one (the
  # merge it calls for is section 8's).
  def self.paste!(contact, pasted)
    url = normalize_url(pasted) or raise Refused, NOT_A_PROFILE
    other = where(linkedin_url: url).where.not(contact:).first
    raise Refused, "This is already #{other.contact.display_name}" if other

    profile = contact.profile || contact.build_profile
    transaction do
      contact.rejected_linkedin_urls.where(linkedin_url: url).destroy_all
      profile.assign_url(url)
      profile.save!
    end
    profile.tap(&:look_up_later)
  end

  # A lookup's answer (LinkedinProfile#replace_with!). LinkedIn's name fills the Contact's name
  # only when it is blank (section 5).
  def replace_with!(...)
    super
    contact.update!(name:) if contact.name.blank? && name.present?
  end

  # Not them: deleted for good, photo and raw record included, and its URL remembered so it is
  # never offered for this Contact again (ADR 0003): dropped from the Possible matches, which show
  # again.
  def not_them!
    transaction do
      contact.rejected_linkedin_urls.find_or_create_by!(linkedin_url:)
      contact.possible_matches.where(linkedin_url:).delete_all
      destroy!
    end
  end

  # Whether LinkedIn's current company is neither the Contact's Company's name nor its Company
  # profile's LinkedIn page ("LinkedIn says they work at X").
  def works_elsewhere?
    company = contact.company
    return false unless company && current_company_name

    !company.known_on_linkedin_as?(name: current_company_name, linkedin_url: current_company_linkedin_url)
  end

  private

  # LinkedinProfile's hook: the job that looks it up.
  def lookup_job = LookUpContactProfileJob
end
