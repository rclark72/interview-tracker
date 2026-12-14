# How a Follow-up reads wherever it shows: on a Home card, in What's next and in the timeline
# (release one spec, sections 10 and 12).
module FollowUpsHelper
  # The kinds as the Glossary names them.
  KIND_LABELS = {
    "reply_owed" => "Reply owed", "deadline" => "Deadline", "prep" => "Prep", "thank_you" => "Thank-you", "own" => "Own"
  }.freeze

  def follow_up_kind(follow_up) = KIND_LABELS.fetch(follow_up.kind)

  # Its due date as the owner reads it: "Thu 10 Dec".
  def follow_up_due_date(follow_up) = follow_up.due_on.strftime("%a %-d %b")

  # Its due date in What's next: "due Thu 10 Dec".
  def follow_up_due(follow_up) = "due #{follow_up_due_date(follow_up)}"

  # A card's next Follow-up: what the owner owes, and when, or that it is overdue.
  def follow_up_label(follow_up)
    due = follow_up.overdue? ? "overdue" : (follow_up_due_date(follow_up) if follow_up.due_on)
    [ "You: #{follow_up.what}", due ].compact.join(" · ")
  end

  # Where a Follow-up came from: the Email that asked (a link to it among the Conversations), the
  # Interview it is for, or the owner. A Follow-up outlives its Email or Interview; once that is
  # gone, the kind of source is named instead.
  def follow_up_source(follow_up)
    if follow_up.from_email?
      return "from an Email" unless follow_up.email

      safe_join([ "from ", link_to(follow_up.email.subject.presence || "(no subject)", "##{dom_id(follow_up.email)}") ])
    elsif follow_up.from_interview?
      follow_up.interview ? "for #{interview_title(follow_up.interview)}" : "for an Interview"
    else
      "added by you"
    end
  end
end
