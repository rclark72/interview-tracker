# Hand merges (release one spec, section 12), one nested controller per kind: Opportunities,
# Companies, Agencies and Contacts. Without an other_id it shows cards to pick the other record
# from; with one it shows a single confirm screen: which one carries on, what it takes from the
# other, and which conflicts become Suggested changes. No details are picked
# (docs/adr/0004-every-merge-automatic-and-undoable.md); the one question left is which of two
# Contacts' different confirmed Contact profiles is theirs. Opened from a link into the merge
# dialog it renders inside the dialog's frame; visited directly it is a page. Subclasses name the
# records that can merge in merge_scope.
class MergesController < ApplicationController
  before_action :find_records

  def new
    @groups = picker_groups unless @other
    @return_to = return_to || (referer_path if turbo_frame_request?)
  end

  def create
    return head(:unprocessable_entity) unless @merge

    merge = @merge.merge!
    redirect_to return_to || after_merge_path(merge.kept), notice: "Merged."
  rescue ActiveRecord::RecordInvalid => error
    redirect_to url_for(other_id: @other.id, from: params[:from], action: :new), alert: error.record.errors.full_messages.to_sentence
  end

  private

  def find_records
    @record = merge_scope.find(params[:"#{merge_scope.model_name.singular}_id"])
    @other = merge_scope.where.not(id: @record.id).find(params[:other_id]) if params[:other_id].present?
    @merge = HandMerge.between(@record, @other, settled_profile:) if @other
  rescue HandMerge::NotMergeable => error
    redirect_to after_merge_path(@record), alert: error.message
  end

  # A Contact profile the owner settled, before the picker opened or on the confirm screen, as
  # HandMerge.between takes it. Only Contacts have one (Contacts::MergesController).
  def settled_profile = nil

  # [title, records] pairs for the picker, leaving out empty groups.
  def picker_groups
    [ [ nil, merge_scope.where.not(id: @record.id).order(:name).to_a ] ].reject { _2.empty? }
  end

  # Where the page the dialog was opened over lives, to go back to after merging. Only a path on
  # this site.
  def return_to
    path = params[:return_to].to_s
    path if path.start_with?("/") && !path.start_with?("//")
  end

  def referer_path
    uri = URI.parse(request.referer.to_s)
    uri.request_uri if uri.host == request.host
  rescue URI::InvalidURIError
    nil
  end

  # Back to the Opportunity the merge was started from, if any.
  def after_merge_path(_record)
    from = Opportunity.find_by(id: params[:from])
    from ? opportunity_path(from) : root_path
  end
  helper_method :after_merge_path
end
