class Company < ApplicationRecord
  include HasEmailDomains
  include Mergeable
  include HasSuggestedChanges
  include OrganizationName

  has_many :opportunities, dependent: :restrict_with_error
  has_many :contacts, as: :employer, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy
  has_one :profile, class_name: "CompanyProfile", dependent: :destroy

  # A new Company gets its Company profile looked up once it is saved (look_up_profile_later).
  after_create_commit :look_up_profile_later

  validates :name, presence: true

  # Merged-away Companies are kept for Undo (ADR 0004) but never found by name.
  def self.named(name) = unmerged.scoping { super }

  # The owner corrects the name (OrganizationName#rename_by_hand!). It changes on every
  # Opportunity at this Company, or the Company merges into another already called that. With an
  # email domain a renamed Company is still the same one; by name alone it may not be, so its
  # Company profile is looked up again.
  def rename_by_hand!(name)
    super.tap do |merge|
      look_up_profile_later if merge.nil? && domains.empty? && saved_change_to_name?
    end
  end

  def display_name = name

  # Whether a company LinkedIn names, by name or company page URL, is this one: the same name in any
  # case, punctuation and legal suffix (OrganizationName), or its Company profile's LinkedIn page
  # (contact profiles spec, section 5).
  def known_on_linkedin_as?(name:, linkedin_url:)
    named?(name) || linkedin_page&.casecmp?(linkedin_url.to_s)
  end

  # Its Company profile's LinkedIn page, with no trailing slash; nil while it knows none.
  def linkedin_page = profile&.linkedin_url.presence&.chomp("/")

  # Lookups run only once an LLM key is saved (onboarding spec, section 8), which keeps the Demo's
  # Companies local: before that nothing is stored, and saving a key looks up every Company with
  # none (CompanyProfile.look_up_missing_later), so a Company made, renamed or merged meanwhile
  # isn't missed. When the owner asks (by_owner: Look up again), it is held back instead, so they
  # hear why. Held back too, with no LLM call, while the key in use can't make it
  # (CompanyProfile.held_back!). The job checks again when it runs, as the key may have changed
  # meanwhile. Returns the profile, nil when nothing is stored; looking_up? tells whether a lookup
  # was queued.
  def look_up_profile_later(by_owner: false)
    return unless by_owner || LlmKey.in_use.saved?

    CompanyProfile.held_back!(self) || CompanyProfile.looking_up!(self).tap { LookUpCompanyProfileJob.perform_later(self) }
  end
end
