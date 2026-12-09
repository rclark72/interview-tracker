# Rewrite on an Interviewer brief (docs/contact-profiles-spec.md sections 7 and 10): writes it
# again in the background, saying "Writing the brief" over what it said before. Not in the Demo,
# whose briefs are written in advance (section 11), nor on a done or cancelled Interview, which keeps
# its brief as it was (section 7).
class InterviewerBriefsController < ApplicationController
  not_available_in_demo :write_briefs

  def update
    brief = InterviewerBrief.find(params[:id])
    return redirect_back_or_to(root_path) unless brief.interview.open?

    InterviewerBriefs.write_later(brief.contact_profile, on: brief.interview)
    redirect_back_or_to root_path, notice: "Writing the brief again. It takes a minute or so."
  end
end
