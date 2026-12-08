class InterviewsController < ApplicationController
  # The .ics download for an Interview with a time.
  def show
    interview = Interview.find(params[:id])
    return head(:not_found) unless interview.starts_at

    respond_to do |format|
      format.ics do
        send_data interview.to_ics, type: :ics, disposition: "attachment",
                                    filename: "#{interview.opportunity.display_name.parameterize}-#{interview.kind.dasherize}.ics"
      end
    end
  end
end
