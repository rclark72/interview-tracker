# Hand merges (release one spec, section 12), one nested controller per kind: Opportunities,
# Companies and Contacts. The record in the address is the one kept. Without an other_id it
# lists what it could merge with; with one it shows the picker: only the fields that differ, a
# radio each. Subclasses name the records that can merge in merge_scope.
class MergesController < ApplicationController
  before_action :find_records

  def new
    @candidates = candidates unless @other
  end

  def create
    return head(:unprocessable_entity) unless @merge

    picks = params.fetch(:picks, {}).permit(*@merge.kind.fields).to_h
    kept = @merge.merge!(picks)
    redirect_to after_merge_path(kept), notice: "Merged."
  rescue ActiveRecord::RecordInvalid => error
    redirect_to url_for(other_id: @other.id, from: params[:from], action: :new), alert: error.record.errors.full_messages.to_sentence
  end

  private

  def find_records
    @record = merge_scope.find(params[:"#{merge_scope.model_name.singular}_id"])
    @other = merge_scope.where.not(id: @record.id).find(params[:other_id]) if params[:other_id].present?
    @merge = HandMerge.new(@record, @other) if @other
  rescue HandMerge::NotMergeable => error
    redirect_to after_merge_path(@record), alert: error.message
  end

  def candidates
    merge_scope.where.not(id: @record.id).order(:name)
  end

  # Back to the Opportunity the merge was started from, if any.
  def after_merge_path(_record)
    from = Opportunity.find_by(id: params[:from])
    from ? opportunity_path(from) : root_path
  end
  helper_method :after_merge_path
end
