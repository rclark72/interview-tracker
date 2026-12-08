# A Company or Agency, recognised by its own email domains.
module HasEmailDomains
  extend ActiveSupport::Concern

  included do
    has_many :domains, class_name: "OrganizationDomain", as: :organization,
      dependent: :destroy, autosave: true
    validates_associated :domains
  end

  class_methods do
    def for_domain(domain)
      joins(:domains).find_by(organization_domains: { domain: ExcludedDomains.normalize(domain) })
    end
  end

  def domain_names
    domains.map(&:domain)
  end

  def add_domain(domain)
    domains.build(domain: domain)
  end
end
