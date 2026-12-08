# The Follow-up rules that code applies from what it already has: Interviews, time and the owner's
# sent mail (release one spec, section 10). Safe to run any number of times; runs after every poll
# and every applied extraction.
#
# Made by code, on Opportunities not at a final Stage:
# - Prep, per scheduled Interview still ahead, due the day before it in its own zone. It moves
#   with a reschedule and closes as done when the Interview starts.
# - Thank-you, per Interview that took place (its time has passed and it wasn't cancelled), due the
#   day after it. It closes as done when the owner mails anyone in that Interview within 2 days.
# - Neither is made for an Interview more than 2 days past, so a backfill doesn't bring back old
#   ones. Both close as Not needed when their Interview is cancelled.
#
# Closed by sent mail, matched by headers and thread links only:
# - Reply owed, when the owner sends a message in the same thread after the ask.
#
# Backfill: anything made from backfilled mail and still open after the rules above, and due more
# than 14 days before the backfill finished, closes as Not needed.
#
# A Follow-up the owner reopened is only closed again by sent mail stored after the reopen, by a
# final Stage, or by hand.
class FollowUpSweep
  THANK_YOU_WINDOW = 2.days
  PAST_INTERVIEW_LIMIT = 2.days
  STALE_AFTER = 14.days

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
      if prep.nil?
        create_for(interview, :prep, "Prepare for the #{interview_name(interview)}", due_on)
      elsif prep.open? && prep.due_on != due_on
        prep.update!(due_on:)
      end
    end
  end

  def make_thank_yous
    live_interviews.where(status: %w[scheduled done], starts_at: (@now - PAST_INTERVIEW_LIMIT)..@now).find_each do |interview|
      next if interview_follow_up(interview, :thank_you)

      create_for(interview, :thank_you, "Thank the people in the #{interview_name(interview)}",
                 interview.local_starts_at.to_date + 1)
    end
  end

  def close_for_interviews
    FollowUp.open.where(kind: %w[prep thank_you], reopened_at: nil).includes(:interview).find_each do |follow_up|
      interview = follow_up.interview
      if interview.cancelled?
        follow_up.close!(:not_needed, reason: :interview_cancelled, at: @now)
      elsif follow_up.prep? && interview.starts_at <= @now
        follow_up.close!(:done, reason: :interview_started, at: interview.starts_at)
      end
    end
  end

  def close_thank_yous_sent
    FollowUp.open.thank_you.includes(interview: { contacts: :addresses }).find_each do |thank_you|
      interview = thank_you.interview
      people = interview.contacts.flat_map { _1.addresses.map(&:address) }
      window = interview.starts_at..(interview.starts_at + THANK_YOU_WINDOW)
      note = since_reopen(Email.sent.where(sent_at: window), thank_you).order(:sent_at).find do |email|
        [ *email.to_addresses, *email.cc_addresses ].map { ContactAddress.normalize(_1) }.intersect?(people)
      end
      thank_you.close!(:done, reason: :thank_you_sent, email: note, at: note.sent_at) if note
    end
  end

  def close_replies_sent
    FollowUp.open.reply_owed.where.not(email_id: nil).includes(:email).find_each do |reply_owed|
      ask = reply_owed.email
      in_thread = Email.where(inbox_id: ask.inbox_id, thread_key: ask.thread_key)
                       .or(Email.where(in_reply_to: ask.message_id))
                       .or(Email.where("references_header LIKE ?", "%#{Email.sanitize_sql_like(ask.message_id)}%"))
      reply = since_reopen(Email.sent.where(sent_at: ask.sent_at..).where.not(id: ask.id).merge(in_thread), reply_owed)
              .order(:sent_at).first
      reply_owed.close!(:done, reason: :reply_sent, email: reply, at: reply.sent_at) if reply
    end
  end

  def close_stale_backfill
    FollowUp.open.from_email.where(reopened_at: nil).includes(email: :inbox).find_each do |follow_up|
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
