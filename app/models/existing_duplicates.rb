# The one-time pass that ran when every Merge became automatic when sure and undoable
# (docs/adr/0004-every-merge-automatic-and-undoable.md): it checks the Companies, Agencies and
# Contacts already in the tracker, and the open Merge suggestions, against the rules the tracker
# now merges by, and merges the sure ones, each with a Flag, so the owner can undo any of them.
#
# - Two Companies, or two Agencies, made with one name before names matched with legal suffixes
#   and punctuation aside (OrganizationName) go into the oldest.
# - Companies whose Company profiles show they are the same one (AutomaticCompanyMerge). A Company
#   merge brings along the Opportunities it leaves surely the same.
# - Contacts with the same full name at one Company or Agency (AutomaticContactMerge). Two Contacts
#   never share a Contact profile, so the same-profile rule has nothing to find.
# - Open Merge suggestions of two Opportunities that pass the Opportunity rules (AutomaticMerge).
#   Those of other kinds are settled by the checks above: a pair merged answers its suggestion.
#
# Pairs called not the same stay apart. Only records not merged away are checked, so a hand merge
# made before every Merge was recorded, which has nothing to undo it with, stays as it was.
module ExistingDuplicates
  module_function

  def merge_sure_ones!
    merge_same_names!
    Company.unmerged.joins(:profile).order(:id).pluck(:id).each { AutomaticCompanyMerge.merge_if_sure!(Company.find(_1)) }
    Contact.unmerged.where.not(employer_id: nil).order(:id).pluck(:id).each do |id|
      AutomaticContactMerge.merge_same_name!(Contact.find(id))
    end
    AutomaticMerge.sweep_open_suggestions!
  end

  def merge_same_names!
    [ Company, Agency ].each do |kind|
      kind.unmerged.group(:name_key).having("COUNT(*) > 1").pluck(:name_key).each do |key|
        kept, *others = kind.unmerged.where(name_key: key).order(:id).to_a
        others.each do |other|
          next if Merge.not_same?(kept, other)

          kind == Company ? AutomaticCompanyMerge.merge!(kept, other, reason: :same_name) : merge_agencies!(kept, other)
        end
      end
    end
  end

  def merge_agencies!(kept, other)
    Merge.transaction do
      HandMerge.new(kept.reload, other.reload).merge_automatically!(email: nil, reason: :same_name).tap do |merge|
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge)
      end
    end
  end
  private_class_method :merge_same_names!, :merge_agencies!
end
