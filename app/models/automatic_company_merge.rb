# Merges two Companies on its own when a Company profile shows they are the same one
# (docs/adr/0004-every-merge-automatic-and-undoable.md): either Company's profile gives the same
# website or LinkedIn page as the other's, or a website on the other's email domains
# (CompanyProfile#shows_same_company?). The older Company carries on. A Company profile Flagged as
# possibly the wrong company proves nothing until the owner confirms it, which runs this again.
# Never for a pair called not the same (Merge.not_same?).
#
# Each Merge is a HandMerge made automatically, with a Flag. It then cascades: Opportunities the
# Company merge leaves surely the same, by the Opportunity rules for two at one Company
# (AutomaticMerge.sure?), merge too, each with its own Flag and recorded as caused by the Company
# merge, so undoing the Company merge undoes them first (Merge#undo!).
#
# It runs once what showed the match (a Company profile filled, or confirmed) has been saved, so a
# Merge that can't be made loses neither.
class AutomaticCompanyMerge
  # Merges company with each Company its profile, or theirs, shows is the same one, all into the
  # oldest. They are found before the first Merge, which looks the kept Company's profile up again.
  # Returns the Merges made.
  def self.merge_if_sure!(company)
    company = company.reload
    same_companies(company).each_with_object([]) do |other, merges|
      merge = merge!(company, other)
      next unless merge

      merges << merge
      company = merge.kept
    end
  end

  # The Companies company's Company profile, or their own, shows are the same one, oldest first.
  def self.same_companies(company)
    return [] if company.merged_into_id

    Company.unmerged.where.not(id: company.id).includes(:profile, :domains).order(:id).select do |other|
      next false if Merge.not_same?(company, other)

      company.profile&.shows_same_company?(other) || other.profile&.shows_same_company?(company)
    end
  end

  # nil when the two can no longer merge, such as one merged away since. reason: one of
  # MergeSuggestion::REASONS; the one-time pass (ExistingDuplicates) also merges two Companies
  # made with one name before legal suffixes were set aside.
  def self.merge!(first, second, reason: :company_profile_match)
    Merge.transaction(requires_new: true) do
      HandMerge.between(*[ first.reload, second.reload ].sort_by(&:id))
               .merge_automatically!(email: nil, reason:).tap do |merge|
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge)
        cascade!(merge)
      end
    end
  rescue HandMerge::NotMergeable
    nil
  end

  # The Opportunities the Company merge brought over, each tried against those the kept Company
  # already had, through AutomaticMerge.
  def self.cascade!(company_merge)
    moved = Merge::Journal.of(company_merge).moved_ids(:opportunities)
    moved.each do |id|
      opportunity = Opportunity.find_by(id:)
      next unless opportunity && AutomaticMerge.live?(opportunity)

      Opportunity.unmerged.where(company: company_merge.kept).where.not(id: moved).order(:id).find do |existing|
        AutomaticMerge.merge_if_sure!(existing, opportunity, revealed: false, caused_by: company_merge)
      end
    end
  end
end
