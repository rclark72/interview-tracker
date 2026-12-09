# A Contact's search for Possible matches on LinkedIn, and where it stands (Glossary: Possible
# match; docs/contact-profiles-spec.md section 4). One per Contact. It keeps what it searched with:
# the name split at the last space, and the Company profile's LinkedIn page as the company filter,
# or none for a name-only search, whose results may be strangers. The search runs on its own only
# at the moments section 4 lists (start_if_due); otherwise the owner asks with Find on LinkedIn or
# Search again (start!). A name or Company change drops it with the Possible matches (reset!).
class LinkedinSearch < ApplicationRecord
  # searching: the search runs, or waits to. found: it ran; the Possible matches are whatever it
  # found, maybe none. none_of_these: the owner said none of them is the Contact. failed: see
  # failure_reason, ApifyClient::Failed::COULDNT_REACH_LINKEDIN, or the Apify key's fault
  # (ApifyClient::Failed::KEY_FAILURES).
  STATUSES = { searching: "searching", found: "found", none_of_these: "none_of_these", failed: "failed" }.freeze
  FAILURE_REASONS = ApifyClient::Failed::KINDS.map(&:to_s).freeze

  belongs_to :contact

  enum :status, STATUSES, validate: true

  validates :first_name, presence: true
  validates :contact_id, uniqueness: true
  validates :failure_reason, inclusion: { in: FAILURE_REASONS, allow_nil: true }

  # Searches for contact's Possible matches, on the owner's word (Find on LinkedIn, Search again):
  # anyone ContactProfile.eligible? with a name. Each search starts over: what it finds replaces
  # the Possible matches. Returns the search, or nil when there is no name to search for.
  def self.start!(contact)
    first_name, last_name = name_parts(contact.name)
    return unless first_name && Demo.allows?(:look_up_on_linkedin)

    search = contact.linkedin_search || contact.build_linkedin_search
    search.update!(status: :searching, failure_reason: nil, first_name:, last_name:,
                   company_linkedin_url: company_linkedin_url(contact))
    search.tap { SearchLinkedinJob.perform_later(_1) }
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
    ApifyKey.saved? && contact.profile.nil? && (contact.linkedin_search.nil? || contact.linkedin_search.name_only?) && contact.name.to_s.squish.include?(" ") &&
      company_linkedin_url(contact).present? && ContactProfile.eligible?(contact)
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

  # A Contact merge (section 4): the kept Contact keeps its own search, or takes the other's, and
  # its Possible matches lose any URL either Contact rejected, which it now remembers.
  def self.merged!(kept, other)
    where(contact_id: other.id).update_all(contact_id: kept.id) unless exists?(contact_id: kept.id)
    kept.possible_matches.where(linkedin_url: kept.rejected_linkedin_urls.select(:linkedin_url)).delete_all
  end

  # The name split at the last space: [first, last], last nil for a one-word name.
  def self.name_parts(name)
    words = name.to_s.squish.split
    return [] if words.empty?
    return [ words.first, nil ] if words.one?

    [ words[0..-2].join(" "), words.last ]
  end

  def self.company_linkedin_url(contact) = contact.company&.profile&.linkedin_url.presence&.chomp("/")

  # Where finding contact on LinkedIn stands, for the Interview row until a profile is in (section
  # 10): :email_only (no name, so no search), :no_company_page or :first_name_only (why it didn't
  # search on its own: Find on LinkedIn), :not_searched (nor has it yet, such as before the Apify key
  # was saved), or the search's own state: :searching, :matches, :no_one_found, :none_of_these,
  # :couldnt_reach_linkedin or :waiting_for_key.
  def self.state_of(contact)
    search = contact.linkedin_search
    return search.state(contact.possible_matches) if search
    return :email_only if contact.name.blank?
    return :no_company_page if company_linkedin_url(contact).nil?
    return :first_name_only unless contact.name.squish.include?(" ")

    :not_searched
  end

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

  # None of these: every Possible match shown is remembered as not them, so it is never offered
  # for this Contact again, and the Contact is not found until a search or a paste.
  def none_of_these!
    transaction do
      contact.possible_matches.each { contact.rejected_linkedin_urls.find_or_create_by!(linkedin_url: _1.linkedin_url) }
      contact.possible_matches.delete_all
      update!(status: :none_of_these, failure_reason: nil)
    end
  end

  def waiting_for_key? = failed? && ApifyClient::Failed::KEY_FAILURES.include?(failure_reason&.to_sym)
  def couldnt_reach_linkedin? = failed? && failure_reason == ApifyClient::Failed::COULDNT_REACH_LINKEDIN.to_s

  # The actor's input (section 2): no location or job title.
  def input
    { profileScraperMode: "Short", firstName: first_name, lastName: last_name,
      currentCompanies: ([ company_linkedin_url ] if company_linkedin_url), strictSearch: true, maxPages: 1 }.compact
  end
end
