class Company < ApplicationRecord
  include HasEmailDomains

  has_many :opportunities, dependent: :restrict_with_error
  has_many :contacts, as: :employer, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy
  has_one :profile, class_name: "CompanyProfile", dependent: :destroy

  # Set on a Company made without a Company profile, such as the Demo's: none is looked up.
  attr_accessor :without_profile_lookup

  # A new Company gets its Company profile looked up once it is saved.
  after_create_commit :look_up_profile_later, unless: :without_profile_lookup

  validates :name, presence: true

  def self.named(name)
    where("lower(name) = ?", name.to_s.squish.downcase).first
  end

  # The owner corrects the name. It changes on every Opportunity at this Company. Another
  # Company already called that is the same one, so it is merged instead.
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

  def look_up_profile_later
    CompanyProfile.looking_up!(self)
    LookUpCompanyProfileJob.perform_later(self)
  end
end
