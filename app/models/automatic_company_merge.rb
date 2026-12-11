# Merges two Companies on its own when a Company profile shows they are the same one
# (docs/adr/0004-every-merge-automatic-and-undoable.md): the profile just looked up gives the same
# website or LinkedIn page as another Company's, or a website on another Company's email domains.
# The older Company carries on. A profile Flagged as possibly the wrong company
# (CompanyProfileLookup) proves nothing until the owner confirms it, which runs this again; the
# same goes for the other Company's profile. Never for a pair called not the same
# (Merge.not_same?).
#
# Each Merge is a HandMerge made automatically, with a Flag. It then cascades: Opportunities the
# Company merge leaves surely the same, by ADR 0002's rules for two at one Company
# (AutomaticMerge.sure?), merge too, each with its own Flag and recorded as caused by the Company
# merge, so undoing the Company merge undoes them first (Merge#undo!).
class AutomaticCompanyMerge
  # Merges company with each Company its profile shows is the same one. Returns the Merges made.
  def self.merge_if_sure!(company)
    merges = []
    loop do
      company = company.reload
      other = same_companies(company).first
      break unless other

      merges << merge!(company, other)
      company = merges.last.kept
    end
    merges
  end

  # The Companies company's Company profile shows are the same one, oldest first; none while the
  # profile isn't found, or is Flagged as possibly the wrong company.
  def self.same_companies(company)
    profile = company.profile
    return [] if company.merged_into_id || !trusted?(company)

    Company.unmerged.where.not(id: company.id).includes(:profile, :domains).order(:id).select do |other|
      next false if Merge.not_same?(company, other)

      CompanyProfile.website_on?(profile.website, other.domain_names) ||
        (trusted?(other) && profile.same_company_as?(other.profile))
    end
  end

  # A found profile that no open Flag says may be the wrong company.
  def self.trusted?(company)
    company.profile&.found? && !company.flags.open.where(change_kind: :profile).exists?
  end

  def self.merge!(first, second)
    Merge.transaction do
      HandMerge.between(*[ first, second ].sort_by(&:id)).merge_automatically!(email: nil, reason: :same_profile).tap do |merge|
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge)
        cascade!(merge)
      end
    end
  end

  # The Opportunities the Company merge brought over, each tried against those the kept Company
  # already had, through AutomaticMerge.
  def self.cascade!(company_merge)
    moved = company_merge.journal.dig("rows", "opportunities") || []
    moved.each do |id|
      opportunity = Opportunity.find_by(id:)
      next unless opportunity && AutomaticMerge.live?(opportunity)

      Opportunity.unmerged.where(company: company_merge.kept).where.not(id: moved).order(:id).each do |existing|
        next unless AutomaticMerge.merge_if_sure!(existing, opportunity.reload, revealed: false, caused_by: company_merge)

        break
      end
    end
  end
end
