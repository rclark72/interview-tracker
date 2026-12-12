# The one-time pass, for when every Merge became automatic when sure and undoable
# (docs/adr/0004-every-merge-automatic-and-undoable.md): it checks the Companies, Agencies and
# Contacts already in the tracker, and the open Merge suggestions, against the rules the tracker
# now merges by, and merges the sure ones, each with a Flag, so the owner can undo any of them.
# MergeSureDuplicatesJob runs it once.
#
# - Two Companies, or two Agencies, made with one name before names matched with legal suffixes
#   and punctuation aside (OrganizationName) go into the oldest (AutomaticMerge.same_name!).
# - Companies whose Company profiles show they are the same one (AutomaticCompanyMerge). A Company
#   merge brings along the Opportunities it leaves surely the same.
# - Contacts with the same full name at one Company or Agency (AutomaticContactMerge). Two Contacts
#   never share a Contact profile, so the same-profile rule has nothing to find.
# - Open Merge suggestions of two Opportunities that pass the Opportunity rules (AutomaticMerge).
#   Those of other kinds are settled by the checks above: a pair merged answers its suggestion.
# - Any two live Opportunities at one Company that pass the Opportunity rules for two at one
#   Company (AutomaticMerge.sure?), with or without a suggestion: one with a blank Role title never
#   got one, as a blank title is never similar.
#
# Pairs called not the same stay apart. Only records not merged away are checked, so a hand merge
# made before every Merge was recorded, which has nothing to undo it with, stays as it was.
module ExistingDuplicates
  module_function

  def merge_sure_ones!
    [ Company, Agency ].each { merge_same_names!(_1) }
    each_one(Company.unmerged.joins(:profile)) { AutomaticCompanyMerge.merge_if_sure!(_1) }
    each_one(Contact.unmerged.where.not(employer_id: nil)) { AutomaticContactMerge.merge_same_name!(_1) }
    AutomaticMerge.sweep_open_suggestions!
    merge_sure_opportunity_pairs!
  end

  # Each live Opportunity, oldest first, tried against the older live ones at its Company; the first
  # it is sure of keeps it. A merge changes the Company's live ones, so each is read afresh.
  def merge_sure_opportunity_pairs!
    each_one(Opportunity.unmerged.where.not(company_id: nil)) do |opportunity|
      next unless AutomaticMerge.live?(opportunity)

      Opportunity.unmerged.where(company_id: opportunity.company_id).where(id: ...opportunity.id).order(:id).find do |older|
        AutomaticMerge.merge_if_sure!(older, opportunity, revealed: false)
      end
    end
  end

  def merge_same_names!(kind)
    kind.unmerged.group(:name_key).having("COUNT(*) > 1").pluck(:name_key).each do |name_key|
      kept, *others = kind.unmerged.where(name_key:).order(:id).to_a
      others.each { AutomaticMerge.same_name!(kept, _1) unless Merge.not_same?(kept, _1) }
    end
  end

  # Each record of scope, oldest first, read afresh, as an earlier Merge may have changed it.
  def each_one(scope)
    scope.order(:id).pluck(:id).each { yield scope.klass.find(_1) }
  end
  private_class_method :merge_same_names!, :merge_sure_opportunity_pairs!, :each_one
end
