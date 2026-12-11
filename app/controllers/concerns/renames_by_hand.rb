# The owner corrects a Company's or an Agency's name from the Company panel of an Opportunity. A
# name another of its kind already has merges the two instead, with a Flag
# (OrganizationName#rename_by_hand!). Controllers name the records in rename_scope.
module RenamesByHand
  extend ActiveSupport::Concern

  def update
    record = rename_scope.find(params[:id])
    merge = record.rename_by_hand!(params[:value])
    redirect_back_or_to root_path, notice: renamed_notice(record, merge)
  rescue ActiveRecord::RecordInvalid => error
    redirect_back_or_to root_path, alert: error.record.errors.full_messages.to_sentence
  end

  private

  # merge: the Merge the rename made, or nil for a plain rename.
  def renamed_notice(record, merge)
    return "#{record.model_name.human} renamed to #{record.name}." unless merge

    "Merged with #{merge.kept.name}, which already had that name."
  end
end
