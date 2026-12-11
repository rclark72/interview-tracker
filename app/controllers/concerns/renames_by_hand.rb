# The owner corrects a Company's or an Agency's name from the Company panel of an Opportunity. A
# name another of its kind already has merges the two instead, with a Flag
# (OrganizationName#rename_by_hand!). Controllers name the records in rename_scope.
module RenamesByHand
  extend ActiveSupport::Concern

  def update
    record = rename_scope.find(params[:id])
    merge = record.rename_by_hand!(params[:value])
    notice = merge ? "Merged with #{merge.kept.name}, which already had that name." : "#{record.model_name.human} renamed to #{record.name}."
    redirect_back_or_to root_path, notice:
  rescue ActiveRecord::RecordInvalid => error
    redirect_back_or_to root_path, alert: error.record.errors.full_messages.to_sentence
  end
end
