# Hand merges of two Opportunities, Companies or Contacts (release one spec, section 12). The
# record in the address is the one kept. Without an other_id it lists what it could merge with;
# with one it shows the picker: only the fields that differ, a radio each.
class MergesController < ApplicationController
  before_action :find_records

  def new
    @candidates = candidates unless @other
  end

  def create
    return head(:unprocessable_entity) unless @merge

    picks = params.fetch(:picks, {}).permit(*HandMerge::KINDS.fetch(@record.class).fields).to_h
    kept = @merge.merge!(picks)
    redirect_to after_merge_path(kept), notice: "Merged."
  end

  private

  def find_records
    @record = scope.find(params[:opportunity_id] || params[:company_id] || params[:contact_id])
    @other = scope.where.not(id: @record.id).find(params[:other_id]) if params[:other_id].present?
    @merge = HandMerge.new(@record, @other) if @other
  rescue HandMerge::NotMergeable => error
    redirect_to after_merge_path(@record), alert: error.message
  end

  def scope
    if params[:opportunity_id] then Opportunity.unmerged.includes(:company, :agency)
    elsif params[:company_id] then Company.all
    else Contact.includes(:addresses, :employer)
    end
  end

  def candidates
    others = scope.where.not(id: @record.id)
    @record.is_a?(Opportunity) ? others.order(updated_at: :desc) : others.order(:name)
  end

  # Back to the Opportunity: the kept one, or the one the merge was started from.
  def after_merge_path(record)
    return opportunity_path(record) if record.is_a?(Opportunity)

    from = Opportunity.find_by(id: params[:from])
    from ? opportunity_path(from) : root_path
  end
  helper_method :after_merge_path
end
