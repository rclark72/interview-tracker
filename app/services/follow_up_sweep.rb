# The Follow-up rules that code applies from what it already has: Interviews, time and the owner's
# sent mail (release one spec, section 10). Safe to run any number of times; runs after every poll
# and every applied extraction.
#
# Made by code, on Opportunities not at a final Stage:
# - Prep, per scheduled Interview still ahead, due the day before it in its own zone. It moves
#   with a reschedule and closes as done when the Interview starts. An Interview cancelled or
#   started and then given a new time gets a new Prep.
# - Thank-you, per Interview that took place (its time has passed and it wasn't cancelled), due the
#   day after it. It closes as done when the owner mails anyone in that Interview within 2 days.
# - Neither is made for an Interview more than 2 days past, so a backfill doesn't bring back old
#   ones. Both close as Not needed when their Interview is cancelled (Interview does that).
#
# Closed by sent mail, matched by headers and thread links only:
# - Reply owed, when the owner sends a message in the same thread after the ask.
#
# Backfill: anything made from backfilled mail and still open after the rules above, and due more
# than 14 days before the backfill finished, closes as Not needed.
#
# A Follow-up the owner reopened is not closed again by what was already there at the reopen:
# sent mail stored before it, an Interview start already past, or the backfill rule. A later
# cancellation, a final Stage or the owner can still close it.
class FollowUpSweep
  THANK_YOU_WINDOW = 2.days
  PAST_INTERVIEW_LIMIT = 2.days
  STALE_AFTER = 14.days
  # A Prep closed for one of these was for a time that has since moved: a new time gets a new one.
  MOVED_ON_REASONS = %w[interview_cancelled interview_started].freeze

  def self.call(now: Time.current)
    new(now).call
  end

  def initialize(now)
    @now = now
  end

  def call
    ApplicationRecord.transaction do
      make_prep
      make_thank_yous
      close_for_interviews
      close_thank_yous_sent
      close_replies_sent
      close_stale_backfill
    end
  end

  private

  def live_interviews
    Interview.joins(:opportunity).where.not(opportunities: { stage: Stage::FINAL }).includes(:opportunity)
  end

  def make_prep
    live_interviews.scheduled.where(starts_at: @now..).find_each do |interview|
      due_on = interview.local_starts_at.to_date - 1
      prep = interview_follow_up(interview, :prep)
      if prep.nil? || prep.closed_reason.in?(MOVED_ON_REASONS)
        create_for(interview, :prep, "Prepare for the #{interview_name(interview)}", due_on)
      elsif prep.open? && prep.due_on != due_on
        prep.update!(due_on:)
      end
    end
  end

  def make_thank_yous
    live_interviews.where(status: %i[scheduled done], starts_at: (@now - PAST_INTERVIEW_LIMIT)..@now).find_each do |interview|
      next if interview_follow_up(interview, :thank_you)

      create_for(interview, :thank_you, "Thank the people in the #{interview_name(interview)}",
                 interview.local_starts_at.to_date + 1)
    end
  end

  # A reopened Prep closes again only for a start the owner hadn't seen: one after the reopen.
  def close_for_interviews
    FollowUp.open.prep.includes(:interview).find_each do |prep|
      starts_at = prep.interview&.starts_at
      next unless starts_at && starts_at <= @now
      next if prep.reopened_at && starts_at <= prep.reopened_at

      prep.close!(:done, reason: :interview_started, at: starts_at)
    end
  end

  def close_thank_yous_sent
    FollowUp.open.thank_you.where.not(interview_id: nil).includes(interview: { contacts: :addresses }).find_each do |thank_you|
      interview = thank_you.interview
      interviewer_addresses = Contact.addresses_of(interview.contacts)
      window = interview.starts_at..(interview.starts_at + THANK_YOU_WINDOW)
      thank_you_note = since_reopen(Email.sent.where(sent_at: window), thank_you).order(:sent_at).find do |email|
        email.recipient_addresses.intersect?(interviewer_addresses)
      end
      thank_you.close!(:done, reason: :thank_you_sent, email: thank_you_note, at: thank_you_note.sent_at) if thank_you_note
    end
  end

  def close_replies_sent
    FollowUp.open.reply_owed.where.not(email_id: nil).includes(:email).find_each do |reply_owed|
      ask = reply_owed.email
      in_thread = ask.thread
                     .or(Email.where(in_reply_to: ask.message_id))
                     .or(Email.where("references_header LIKE ?", "%#{Email.sanitize_sql_like(ask.message_id)}%"))
      reply = since_reopen(Email.sent.where(sent_at: ask.sent_at..).where.not(id: ask.id).merge(in_thread), reply_owed)
              .reorder(:sent_at).first
      reply_owed.close!(:done, reason: :reply_sent, email: reply, at: reply.sent_at) if reply
    end
  end

  def close_stale_backfill
    FollowUp.open.from_email.where(reopened_at: nil).where.not(email_id: nil).includes(email: :inbox).find_each do |follow_up|
      inbox = follow_up.email.inbox
      backfilled = inbox.backfilled_at.nil? || follow_up.email.created_at <= inbox.backfilled_at
      next unless backfilled && follow_up.due_on

      finished_on = (inbox.backfilled_at || @now).to_date
      follow_up.close!(:not_needed, reason: :stale_backfill, at: @now) if follow_up.due_on < finished_on - STALE_AFTER
    end
  end

  def since_reopen(emails, follow_up)
    follow_up.reopened_at ? emails.where("emails.created_at > ?", follow_up.reopened_at) : emails
  end

  def interview_follow_up(interview, kind)
    FollowUp.where(interview:, kind:).order(:id).last
  end

  def create_for(interview, kind, what, due_on)
    interview.opportunity.follow_ups.create!(kind:, what:, due_on:, source: :interview, interview:)
  end

  def interview_name(interview)
    "#{interview.kind.humanize(capitalize: false)} interview"
  end
end
