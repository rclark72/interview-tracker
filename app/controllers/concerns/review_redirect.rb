# After the owner answers a review item: back to the open Review list when it was answered there,
# else back to the page it was answered on.
module ReviewRedirect
  extend ActiveSupport::Concern

  private

  def back_after_review(fallback, **flash)
    if params[:from] == "review_list"
      redirect_to root_path(review: "open"), **flash
    else
      redirect_back_or_to(fallback || root_path, **flash)
    end
  end
end
