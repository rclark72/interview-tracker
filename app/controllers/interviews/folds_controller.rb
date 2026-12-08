# "Same as…" on an Interview card: the owner folds an Interview into another one of its
# Opportunity, as the same conversation. One with a calendar invite always survives. It can't be
# undone, like the owner's other merges.
class Interviews::FoldsController < ApplicationController
  def create
    other = Interview.find(params[:interview_id])
    opportunity = other.opportunity
    keeper = opportunity.interviews.where.not(id: other.id).find(params[:into_id])
    keeper, other = other, keeper if other.calendar_uid.present? && keeper.calendar_uid.blank?

    ApplicationRecord.transaction { InterviewDuplicates.new(opportunity).fold!(other, into: keeper) }
    redirect_to opportunity_path(opportunity, anchor: "interviews-heading"),
                notice: "Folded the two #{keeper.kind.humanize.downcase} interviews into one."
  end
end
