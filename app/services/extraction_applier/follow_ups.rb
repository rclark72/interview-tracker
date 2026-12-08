class ExtractionApplier
  # Applies the Follow-ups one entry of an answer names to its Opportunity (release one spec,
  # section 10). Never raises a Flag, at any confidence.
  #
  # - A Reply owed is due on the date asked, else 1 working day after the Email, by the Email's
  #   own date. At most one is open per thread: a repeated ask keeps the open one.
  # - A Deadline is due on its stated date; one with no date is a Reply owed. It is added only if
  #   no open Deadline on the Opportunity has the same date.
  # - Deadlines the Email says are done close as done, with the Email as what closed them. Only the
  #   Opportunity's own open Deadlines can close this way.
  # - A final Opportunity gets none: they would only close again.
  class FollowUps
    def initialize(opportunity, email:)
      @opportunity = opportunity
      @email = email
    end

    def apply!(asks, completed)
      FollowUps.complete_deadlines!(@opportunity, completed, email: @email)
      return if @opportunity.final?

      asks.each do |ask|
        due_on = parse_date(ask["due_on"])
        if ask["kind"] == "deadline" && due_on
          add_deadline(ask["what"], due_on)
        else
          add_reply_owed(ask["what"], due_on || next_working_day(@email.local_sent_at.to_date))
        end
      end
    end

    # Closes the Opportunity's open Deadlines that an answer's completed_follow_ups name.
    def self.complete_deadlines!(opportunity, completed, email:)
      ids = completed.map { _1["id"] }
      opportunity.follow_ups.open.deadline.where(id: ids).each do |deadline|
        deadline.close!(:done, reason: :deadline_done, email:, at: email.sent_at)
      end
    end

    private

    def add_reply_owed(what, due_on)
      thread = Email.where(inbox_id: @email.inbox_id, thread_key: @email.thread_key).select(:id)
      return if @opportunity.follow_ups.open.reply_owed.exists?(email_id: thread)

      create!(:reply_owed, what, due_on)
    end

    def add_deadline(what, due_on)
      return if @opportunity.follow_ups.open.deadline.exists?(due_on:)

      create!(:deadline, what, due_on)
    end

    def create!(kind, what, due_on)
      @opportunity.follow_ups.create!(kind:, what:, due_on:, source: :email, email: @email)
    end

    def next_working_day(date)
      date += 1
      date += 1 while date.saturday? || date.sunday?
      date
    end

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end
  end
end
