# A hand merge of two Agencies, from the Company panel on an Opportunity page or from "Merge…" on
# their Merge suggestion, as for Companies.
class Agencies::MergesController < MergesController
  private

  def merge_scope
    Agency.unmerged
  end
end
