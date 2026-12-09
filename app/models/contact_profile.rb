# What LinkedIn says about a Contact whose profile the owner has confirmed (Glossary: Contact
# profile; docs/contact-profiles-spec.md section 5). One per Contact, one per LinkedIn URL. Stored
# and looked up as the Owner profile is (LinkedinProfile). The owner can't edit it, only look it up
# again or say "Not them".
class ContactProfile < ApplicationRecord
  # Web findings (section 6), looked up after the profile arrives (WebFindingsLookup):
  # looking_up, found, skipped while the LLM key in use can't search (no warning), waiting_for_key
  # while no LLM key is saved or it is failing (LlmKeyCatchUpJob), or failed; nil when never looked
  # up, as in the Demo (section 11). Each lookup starts by clearing what an earlier one kept, so
  # they are replaced on Look up again even when the new one ends with none.
  WEB_FINDINGS_STATUSES = { looking_up: "looking_up", found: "found", skipped: "skipped",
                            waiting_for_key: "waiting_for_key", failed: "failed" }.freeze
  # What a refusal of the LLM key in use (LlmKey#refusal, LlmClient::Failed#refusal) does to them.
  WEB_FINDINGS_HELD_BACK = { not_saved: :waiting_for_key, failing: :waiting_for_key, cant_search: :skipped }.freeze
  # Cleared with the LinkedIn facts when a new URL is pasted (assign_url).
  WEB_FINDINGS = %w[web_findings web_findings_status].freeze

  include LinkedinProfile

  belongs_to :contact
  # Every Interviewer brief built from it (section 7), deleted with it, done and cancelled
  # Interviews' too.
  has_many :briefs, class_name: "InterviewerBrief", dependent: :delete_all

  # Once another LinkedIn URL is saved, the briefs on open Interviews go with the facts the old one
  # brought, to be written again from the new one; done and cancelled Interviews keep theirs as
  # they were (section 7).
  after_update -> { briefs.on_open_interviews.delete_all }, if: :saved_change_to_linkedin_url?

  enum :web_findings_status, WEB_FINDINGS_STATUSES, prefix: :web_findings, validate: { allow_nil: true }

  validates :linkedin_url, uniqueness: true
  validates :contact_id, uniqueness: true

  # Whether contact can be looked up on LinkedIn: someone at a Company on a proposed or scheduled
  # Interview, with the hiring manager part on an open Opportunity, or taking part in an Opportunity
  # at Interviewing in any part (section 4), once an Apify key is saved. Never someone at an Agency.
  def self.eligible?(contact) = ApifyKey.saved? && eligible_ids([ contact ]).include?(contact.id)

  # The ids of those of contacts that are eligible, in three queries, for a page that shows many
  # people. Leaves the Apify key to the caller.
  def self.eligible_ids(contacts)
    at_company = Contact.at_company.where(id: contacts)
    on_interview = at_company.joins(:interviews).merge(Interview.open_status)
    hiring_managers = at_company.joins(participants: :opportunity).merge(Participant.hiring_manager)
                                .merge(Opportunity.open_stage.unmerged)
    interviewing = at_company.merge(Contact.on_interviewing_opportunities)
    on_interview.distinct.pluck(:id).to_set | hiring_managers.distinct.pluck(:id) | interviewing.pluck(:id)
  end

  # A paste or This is them naming a URL that is already another Contact's Contact profile: two
  # Contacts never share one, so nothing is confirmed and the owner is asked "This is already
  # {other Contact}. Merge them?" (section 8). profile: the other Contact's.
  class TakenByAnotherContact < Refused
    attr_reader :profile

    def initialize(profile)
      @profile = profile
      super("This is already #{profile.contact.display_name}. Merge them?")
    end

    # The Contact merge it offers, as new_contact_merge_path takes it: with the other Contact, and
    # this Contact profile settled (MergesController#settled_profile).
    def merge_params = { "other_id" => profile.contact_id, "profile_id" => profile.id }
  end

  # Confirms the pasted URL as contact's Contact profile and starts the lookup. A paste counts as
  # confirmed, even of a URL once said to be not them. A new URL clears the facts the old one
  # brought, so they never show under it. Raises Refused for anything but a LinkedIn profile
  # address, and TakenByAnotherContact for one already another Contact's.
  def self.paste!(contact, pasted)
    url = normalize_url(pasted) or raise Refused, NOT_A_PROFILE
    other = where(linkedin_url: url).where.not(contact:).first
    raise TakenByAnotherContact, other if other

    profile = contact.profile || contact.build_profile
    transaction do
      contact.rejected_linkedin_urls.where(linkedin_url: url).destroy_all
      profile.assign_url(url)
      profile.save!
    end
    profile.tap(&:look_up_later)
  end

  # Two Contacts' Contact profiles become one in a Contact merge (section 8): picked, or else the
  # only confirmed one, or else the kept Contact's, goes to kept. The other is deleted, with every
  # Interviewer brief built from it, done and cancelled Interviews' too, and its URL is remembered
  # as Not them for kept. The rejected URLs themselves are combined with the rest of the merge, so
  # the URL kept stays rejected if either side once rejected it, as "Rejections from both sides are
  # combined" says.
  def self.merge!(kept, other, picked: nil)
    profiles = where(contact: [ kept, other ]).sort_by { _1.contact_id == kept.id ? 0 : 1 }
    picked ||= profiles.find(&:confirmed?) || profiles.first
    (profiles - [ picked ]).each do |dropped|
      kept.rejected_linkedin_urls.find_or_create_by!(linkedin_url: dropped.linkedin_url)
      dropped.destroy!
    end
    picked&.update!(contact: kept)
    [ kept, other ].each { _1.association(:profile).reset }
  end

  # Whether it stands as the Contact's, the "confirmed profile" of section 8: anything but one
  # LinkedIn has no profile at, which shows the Possible matches again with Search again (section 5).
  def confirmed? = !not_found?

  # A new URL clears the web findings the old one brought too (LinkedinProfile#assign_url).
  def assign_url(url)
    assign_attributes(WEB_FINDINGS.index_with(nil)) unless linkedin_url == url
    super
  end

  # A lookup's answer (LinkedinProfile#replace_with!). LinkedIn's name fills the Contact's name
  # only when it is blank (section 5).
  def replace_with!(...)
    super
    contact.update!(name:) if contact.name.blank? && name.present?
  end

  # LinkedinProfile's hook, once a lookup has found the profile: its web findings are looked up
  # next (section 6).
  def arrived = look_up_web_findings_later

  # Looks up its web findings in the background (section 6), once the profile has arrived. What an
  # earlier lookup kept goes now, not when the new one lands.
  def look_up_web_findings_later
    update!(web_findings: nil, web_findings_status: :looking_up)
    LookUpWebFindingsJob.perform_later(self)
  end

  # Writes its Interviewer briefs in the background (section 7), once it has arrived with its web
  # findings: one for every proposed or scheduled Interview the Contact is on, new or again. Done
  # and cancelled Interviews keep theirs as they were. While its web findings are still being
  # looked up nothing is written: they write them once they land.
  def write_briefs_later
    contact.interviews.open_status.find_each { write_brief_later(_1) }
  end

  # The Contact was put on interview: its brief is written now, unless it already has one there
  # that is written or being written. Only an Interview fold puts a Contact on an Interview that
  # holds their brief, which it brought along from the Interview folded away (section 8: the kept
  # Interview "takes the other's" brief); one that had failed is written again. No Contact is taken
  # off an Interview and put back, so no brief is kept from before.
  def put_on(interview)
    existing = briefs.find_by(interview:)
    write_brief_later(interview) unless existing && !existing.failed?
  end

  # Writes its brief for interview, new or again, if the interview is proposed or scheduled and the
  # profile is in, unless its web findings are still being looked up, which writes it once they land.
  def write_brief_later(interview)
    InterviewerBrief.write_later(interview, self) if shows_facts? && !web_findings_looking_up? && interview.open?
  end

  # Its Interviewer brief for interview, if one has been made, found among the loaded briefs.
  def brief_for(interview) = briefs.find { _1.interview_id == interview.id }

  # Whether interview shows a brief from it (section 10): one has been made, or one will be once
  # its web findings land, which says "Writing the brief" meanwhile.
  def shows_brief_on?(interview)
    shows_facts? && (brief_for(interview).present? || (web_findings_looking_up? && interview.open?))
  end

  # Holds its web findings back, with no call, for refusal (WEB_FINDINGS_HELD_BACK): they wait
  # for the key, or are skipped while it can't search. Returns nil when there is no refusal.
  def web_findings_held_back!(refusal)
    update!(web_findings_status: WEB_FINDINGS_HELD_BACK.fetch(refusal)) if refusal
  end

  # Not them: deleted for good, photo, raw record and web findings included, and its URL remembered
  # so it is never offered for this Contact again (ADR 0003): dropped from the Possible matches,
  # which show again.
  def not_them!
    transaction do
      contact.rejected_linkedin_urls.find_or_create_by!(linkedin_url:)
      contact.possible_matches.where(linkedin_url:).delete_all
      destroy!
    end
  end

  # What its web findings are looked up by (section 6, WebFindingsLookup): the name and current
  # Company, with the past Companies a source may name instead.
  def web_search_anchor
    lines = [ "Name: #{name}" ]
    lines << "Current job: #{[ current_title, current_company_name ].compact.join(' at ')}" if current_company_name
    past = past_experience.filter_map { _1[:company] }.uniq - [ current_company_name ]
    lines << "Past companies: #{past.join(', ')}" if past.any?
    lines.join("\n")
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
