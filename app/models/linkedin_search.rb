# A Contact's search for Possible matches on LinkedIn, and where it stands (Glossary: Possible
# match; docs/contact-profiles-spec.md section 4). One per Contact. It keeps what it searched with:
# the name split at the last space (Contact#name_parts), and the Company profile's LinkedIn page
# as the company filter, or none for a name-only search, whose results may be strangers. The search
# runs on its own only at the moments section 4 lists (start_if_due); otherwise the owner asks with
# Find on LinkedIn or Search again (start!), with the company filter whenever there is one. A name
# or Company change drops it with the Possible matches (reset!). Whether it may go to Apify is
# LinkedinLookup's to say.
class LinkedinSearch < ApplicationRecord
  # searching: the search runs, or waits to. found: it ran; the Possible matches are whatever it
  # found, maybe none. none_of_these: the owner said none of them is the Contact. failed: see
  # failure_reason, ApifyClient::Failed::COULDNT_REACH_LINKEDIN, or the Apify key's fault
  # (ApifyClient::Failed::KEY_FAILURES).
  STATUSES = { searching: "searching", found: "found", none_of_these: "none_of_these", failed: "failed" }.freeze
  FAILURE_REASONS = ApifyClient::Failed::KINDS.map(&:to_s).freeze

  belongs_to :contact

  enum :status, STATUSES, validate: true
  include ApifyCallFailure

  validates :first_name, presence: true
  validates :contact_id, uniqueness: true
  validates :failure_reason, inclusion: { in: FAILURE_REASONS, allow_nil: true }

  # Searches for contact's Possible matches, on the owner's word (Find on LinkedIn, Search again):
  # anyone LinkedinLookup.eligible? with a name. Each search starts over: what it finds replaces
  # the Possible matches. While the Apify key is failing the search waits for it, with no call,
  # and runs once a test of the key passes (section 9); with no key saved nothing queues until a
  # new key passes one (LinkedinLookup.queue). Returns the search, or nil when there is no name to
  # search for, in the Demo, or for an Agency recruiter.
  def self.start!(contact)
    first_name, last_name = contact.name_parts
    return unless first_name && %i[demo never].exclude?(LinkedinLookup.refusal(contact))

    search = contact.linkedin_search || contact.build_linkedin_search
    search.update!(status: :searching, failure_reason: nil, first_name:, last_name:,
                   company_linkedin_url: contact.company_linkedin_page)
    search.tap { LinkedinLookup.queue(_1, SearchLinkedinJob) }
  end

  # Searches on its own when contact has just become due a search (section 4): eligible, with no
  # Contact profile, a full name (two words or more), and a Company whose Company profile has a
  # LinkedIn page, with no search yet or only one by name alone, from before the Company had its
  # page. Anyone else eligible gets Find on LinkedIn instead.
  def self.start_if_due(contact)
    contact = Contact.find_by(id: contact.id) or return # read afresh, leaving the caller's copy as it is
    start!(contact) if due?(contact)
  end

  def self.due?(contact)
    contact.profile.nil? && contact.full_name? && contact.company_linkedin_page.present? &&
      (contact.linkedin_search.nil? || contact.linkedin_search.name_only?) && LinkedinLookup.eligible?(contact)
  end

  # A name or Company change (section 4): the Possible matches are dropped with the search, the
  # rejected URLs stay, and the search runs again if it is due. A confirmed Contact profile stays
  # as it is, with no search.
  def self.reset!(contact)
    transaction do
      PossibleMatch.where(contact_id: contact.id).delete_all
      where(contact_id: contact.id).destroy_all
    end
    start_if_due(contact)
  end

  # A Contact merge (sections 4 and 8), once the two sides' Possible matches and rejected URLs are
  # combined on the kept Contact: with a confirmed Contact profile kept, the Possible matches and
  # the search are dropped. Without one, or with one LinkedIn has no profile at, the kept Contact keeps its own search, or takes the other's, and its
  # Possible matches lose any URL either Contact rejected. A name or Company the kept Contact takes
  # from the other, or later from the Merge's Suggested change, searches again, as any name or
  # Company change does (reset!).
  def self.merged!(kept, other)
    if ContactProfile.find_by(contact_id: kept.id)&.confirmed?
      PossibleMatch.where(contact_id: kept.id).delete_all
      where(contact_id: [ kept.id, other.id ]).delete_all
      return
    end

    where(contact_id: other.id).update_all(contact_id: kept.id) unless exists?(contact_id: kept.id)
    kept.possible_matches.where(linkedin_url: kept.rejected_linkedin_urls.select(:linkedin_url)).delete_all
  end

  # Where the search stands, for the Interview row or the People list (section 10): :searching,
  # :matches, :no_one_found, :none_of_these, :couldnt_reach_linkedin or :waiting_for_key. matches:
  # the Contact's Possible matches.
  def state(matches)
    if searching? then :searching
    elsif found? then matches.any? ? :matches : :no_one_found
    elsif none_of_these? then :none_of_these
    elsif waiting_for_key? then :waiting_for_key
    else :couldnt_reach_linkedin
    end
  end

  # Whether it searched with no company filter, so what it found may be strangers.
  def name_only? = company_linkedin_url.nil?

  # The search's answer: LinkedIn's records, in its order, minus URLs the owner said are not the
  # Contact, replacing the Possible matches.
  def found!(records)
    rejected = contact.rejected_linkedin_urls.pluck(:linkedin_url).to_set
    matches = records.grep(Hash).filter_map { PossibleMatch.from_record(_1) }.uniq(&:linkedin_url)
                     .reject { rejected.include?(_1.linkedin_url) }
    transaction do
      contact.possible_matches.delete_all
      matches.each_with_index { |match, position| contact.possible_matches.create!(**match.to_h, position:) }
      update!(status: :found, failure_reason: nil)
    end
  end

  def failed!(reason)
    update!(status: :failed, failure_reason: reason.to_s)
  end

  # A search stopped before its call, as its person became an Agency recruiter (LinkedinLookup.run):
  # an Agency recruiter has no search and no Possible matches (section 4).
  def stopped!
    transaction do
      contact.possible_matches.delete_all
      destroy!
    end
  end

  # None of these: every Possible match shown is remembered as not them, so it is never offered
  # for this Contact again, and the Contact is not found until a search or a paste.
  def none_of_these!
    transaction do
      contact.possible_matches.each { contact.rejected_linkedin_urls.find_or_create_by!(linkedin_url: _1.linkedin_url) }
      contact.possible_matches.delete_all
      update!(status: :none_of_these, failure_reason: nil)
    end
  end

  # The actor's input (section 2): no location or job title.
  def input
    { profileScraperMode: "Short", firstName: first_name, lastName: last_name,
      currentCompanies: ([ company_linkedin_url ] if company_linkedin_url), strictSearch: true, maxPages: 1 }.compact
  end
end
