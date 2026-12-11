# A hand merge of two Agencies, from "Merge…" on their Merge suggestion. ADR 0004's slice M3
# (https://github.com/rclark72/interview-tracker/issues/200) adds a way in from the Opportunity
# page, as for Companies.
class Agencies::MergesController < MergesController
  private

  def merge_scope
    Agency.unmerged
  end
end
