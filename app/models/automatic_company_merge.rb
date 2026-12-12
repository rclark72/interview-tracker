# Merges two Companies on its own when a Company profile shows they are the same one
# (docs/adr/0004-every-merge-automatic-and-undoable.md): either Company's profile gives the same
# website or LinkedIn page as the other's, or a website on the other's email domains
# (CompanyProfile#shows_same_company?). The older Company carries on. A Company profile Flagged as
# possibly the wrong company proves nothing until the owner confirms it, which runs this again.
# Never for a pair called not the same (Merge.not_same?).
#
# Each Merge is made through AutomaticMerge.merge!, with a Flag, and brings along the Opportunities
# it leaves surely the same, each with its own Flag, undone first when the Company merge is undone.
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
      merge = AutomaticMerge.merge!(company, other, reason: :company_profile_match)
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
end
