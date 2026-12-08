# The owner's answer to a Flag: the change was right, or undo it.
class FlagsController < ApplicationController
  include ReviewRedirect

  def update
    flag = Flag.open.find(params[:id])
    opportunity = flag.opportunity
    case params.require(:decision)
    when "confirm" then flag.confirm!
    when "undo" then flag.undo!
    else return head(:unprocessable_entity)
    end

    notice = flag.confirmed? ? "Confirmed." : "Undone."
    # Undoing a new Opportunity removes it, so there is no page to go back to.
    if opportunity && !Opportunity.exists?(opportunity.id)
      redirect_to root_path(review: params[:from] == "review_list" ? "open" : nil), notice:
    else
      back_after_review(opportunity, notice:)
    end
  rescue Flag::CannotUndo => error
    back_after_review(opportunity, alert: "Can't undo: #{error.message}.")
  end
end
