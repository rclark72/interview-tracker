# A hand merge of two Companies, from the Company panel on an Opportunity page.
class Companies::MergesController < MergesController
  private

  def merge_scope
    Company.unmerged
  end
end
