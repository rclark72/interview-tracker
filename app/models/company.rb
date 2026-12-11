class Company < ApplicationRecord
  include HasEmailDomains
  include Mergeable
  include OrganizationName

  has_many :opportunities, dependent: :restrict_with_error
  has_many :contacts, as: :employer, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy
  has_one :profile, class_name: "CompanyProfile", dependent: :destroy

  # A new Company gets its Company profile looked up once it is saved, if an LLM key is: lookups
  # run only once one is (onboarding spec, section 8), which keeps the Demo's Companies local.
  after_create_commit :look_up_profile_later, if: -> { LlmKey.in_use.saved? }

  # A new name may be close to another Company's (LikelyDuplicates).
  after_commit -> { LikelyDuplicates.suggest_for(self) }, on: %i[create update], if: :saved_change_to_name_key?

  validates :name, presence: true

  # Merged-away Companies are kept for Undo (ADR 0004) but never found by name.
  def self.named(name) = unmerged.scoping { super }

  # The owner corrects the name. It changes on every Opportunity at this Company. Another
  # Company already called that, case, punctuation and legal suffix aside (OrganizationName), is
  # the same one, so it is merged instead. Its own name with another suffix is a plain rename.
  def rename_by_hand!(name)
    name = name.to_s.squish
    other = Company.named(name)
    if other && other != self
      errors.add(:name, "is taken by another Company: merge with it instead")
      raise ActiveRecord::RecordInvalid, self
    end

    update!(name:)
    # With an email domain the Company is still the same one; by name alone it may not be.
    look_up_profile_later if domains.empty? && saved_change_to_name?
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

  # Held back, with no LLM call, while the key in use can't make it (CompanyProfile.held_back!),
  # so the owner hears why at once. The job checks again when it runs, as the key may have changed
  # meanwhile. Returns the profile; looking_up? tells whether a lookup was queued.
  def look_up_profile_later
    CompanyProfile.held_back!(self) || CompanyProfile.looking_up!(self).tap { LookUpCompanyProfileJob.perform_later(self) }
  end
end
