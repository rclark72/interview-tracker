# A person the owner deals with. Known by email addresses, or by name alone until one is known.
class Contact < ApplicationRecord
  include Mergeable
  include HasSuggestedChanges

  # The Company or Agency they work for, as last seen. A hint, it can change.
  belongs_to :employer, polymorphic: true, optional: true

  has_many :addresses, class_name: "ContactAddress", dependent: :destroy, autosave: true
  has_many :participants, dependent: :destroy
  has_many :opportunities, -> { distinct }, through: :participants
  has_many :interview_contacts, dependent: :destroy
  has_many :interviews, through: :interview_contacts
  # Their confirmed Contact profile, and the LinkedIn URLs the owner said are not them.
  has_one :profile, class_name: "ContactProfile", dependent: :destroy
  has_many :rejected_linkedin_urls, dependent: :destroy
  # Their search for Possible matches on LinkedIn, and what it found (contact profiles spec, section 4).
  has_one :linkedin_search, dependent: :destroy
  has_many :possible_matches, -> { order(:position, :id) }, dependent: :delete_all

  # A name or Company change is a new person to search for (contact profiles spec, section 4).
  after_update_commit -> { LinkedinSearch.reset!(self) }, if: :searched_as_changed?
  # Someone new, or a new name or a new Company or Agency, may be someone already known there
  # (LikelyDuplicates).
  after_commit -> { LikelyDuplicates.suggest_contacts(self) }, on: %i[create update], if: :searched_as_changed?

  validates :employer_type, inclusion: { in: %w[Company Agency] }, allow_nil: true

  scope :at_company, -> { where(employer_type: "Company") }

  # The others not merged away who work for the same Company or Agency as contact; none while
  # contact works for neither.
  def self.same_employer_as(contact)
    return none if contact.employer_id.nil?

    unmerged.where(employer_type: contact.employer_type, employer_id: contact.employer_id).where.not(id: contact.id)
  end

  # Those taking part in any of opportunities: in any part, or on any of its Interviews, past ones
  # included.
  def self.taking_part_in(opportunities)
    on_interviews = InterviewContact.joins(:interview).where(interviews: { opportunity_id: opportunities.select(:id) })
    where(id: Participant.where(opportunity_id: opportunities.select(:id)).select(:contact_id))
      .or(where(id: on_interviews.select(:contact_id)))
  end

  # Those taking part in an Opportunity at Interviewing not merged away (contact profiles spec,
  # section 4), whether or not an Interview is proposed or scheduled.
  def self.on_interviewing_opportunities = taking_part_in(Opportunity.where(stage: "interviewing").unmerged)
  # One merged away gave their addresses to the Contact they went into, so may have neither.
  validate :known_by_name_or_address, unless: :merged_into_id

  def self.for_address(address)
    joins(:addresses).find_by(contact_addresses: { address: ContactAddress.normalize(address) })
  end

  # Every address of the given Contacts. Reads loaded addresses when they are loaded.
  def self.addresses_of(contacts)
    contacts.flat_map { _1.addresses.map(&:address) }
  end

  def add_address(address)
    addresses.build(address: address)
  end

  def profile! = profile || raise(ActiveRecord::RecordNotFound, "#{display_name} has no Contact profile")

  def at_company? = employer_type == "Company"

  # Their employer when it is a Company, not an Agency.
  def company = (employer if at_company?)

  def display_name
    name.presence || addresses.first&.address
  end

  # Their name split at the last space, as LinkedIn is searched with it (contact profiles spec,
  # section 4): [first, last], last nil for a one-word name, or [] with no name. "Mary Ann Okafor"
  # is Mary Ann, Okafor.
  def name_parts
    words = name.to_s.squish.split
    words.size > 1 ? [ words[0..-2].join(" "), words.last ] : words
  end

  def first_name = name_parts.first

  # Whether their name has a last name too: two words or more.
  def full_name? = name_parts.size == 2

  # Whether other works for the same Company or Agency, as both are known now.
  def same_employer?(other)
    employer_id.present? && [ employer_type, employer_id ] == [ other.employer_type, other.employer_id ]
  end

  # Whether other has the same full name, two words or more, case and spacing aside.
  def same_name?(other) = full_name? && name.squish.casecmp?(other.name.to_s.squish)

  # The latest Opportunity not merged away that they take part in, or nil.
  def latest_opportunity = opportunities.unmerged.order(:id).last

  # Their Company's LinkedIn page, the search's company filter; nil at an Agency or while the
  # Company profile knows none.
  def company_linkedin_page = company&.linkedin_page

  # Where finding them on LinkedIn stands, for the Interview row or the People list until a profile
  # is in (contact profiles spec, section 10): the search's own state (LinkedinSearch#state), else
  # :email_only (no name, so no search) or :find_on_linkedin (it didn't search on its own: no
  # Company LinkedIn page, a first name alone, or no Apify key at the time).
  def linkedin_matching_state
    if linkedin_search then linkedin_search.state(possible_matches)
    elsif name.blank? then :email_only
    else :find_on_linkedin
    end
  end

  private

  def searched_as_changed?
    saved_change_to_name? || saved_change_to_employer_id? || saved_change_to_employer_type?
  end

  def known_by_name_or_address
    return if name.present? || addresses.any?

    errors.add(:base, "needs a name or an email address")
  end
end
