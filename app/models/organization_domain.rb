# An email domain that identifies one Company or Agency.
class OrganizationDomain < ApplicationRecord
  belongs_to :organization, polymorphic: true

  normalizes :domain, with: ->(domain) { ExcludedDomains.normalize(domain) }

  validates :domain, presence: true, uniqueness: true,
    format: { with: /\A[a-z0-9-]+(\.[a-z0-9-]+)+\z/, allow_blank: true }
  validate :not_an_excluded_domain

  private

  def not_an_excluded_domain
    case ExcludedDomains.reason_for(domain)
    when :ats then errors.add(:domain, "is an applicant tracking or scheduling host")
    when :personal then errors.add(:domain, "is a personal mail domain")
    end
  end
end
