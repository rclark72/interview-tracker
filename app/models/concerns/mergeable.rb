# An Opportunity, Company or Contact, which can be merged into another of its kind and stays,
# pointing at it, so the Merge can be undone (docs/adr/0004-every-merge-automatic-and-undoable.md).
# ADR 0004 merges Agencies too; they become Mergeable in slice M3
# (https://github.com/rclark72/interview-tracker/issues/200), which first lets them merge at all.
module Mergeable
  extend ActiveSupport::Concern

  included do
    belongs_to :merged_into, class_name: name, optional: true
    # Those merged into it go with it.
    has_many :merged_away, class_name: name, foreign_key: :merged_into_id, inverse_of: :merged_into, dependent: :destroy
    # The Merges it carried on from, or was merged away by. They go with it.
    has_many :merges_kept, class_name: "Merge", as: :kept, dependent: :destroy
    has_many :merges_away, class_name: "Merge", as: :other, dependent: :destroy

    # Those not merged away: the only ones to find, match or look up.
    scope :unmerged, -> { where(merged_into_id: nil) }
  end
end
