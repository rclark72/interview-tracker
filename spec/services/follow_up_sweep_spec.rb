require "rails_helper"

# The code-made rows of the Follow-up kinds table and the closing rules that read sent mail, time
# and Interviews (release one spec, section 10), plus the backfill cleanup.
RSpec.describe FollowUpSweep do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2026, 12, 8, 12) }
  let(:opportunity) { Opportunity.start!(stage: :interviewing) }
  let(:interviewer) do
    Contact.create!(name: "Sam Lee").tap { _1.addresses.create!(address: "sam@acme.example") }
  end

  around { |example| travel_to(now) { example.run } }

  def sweep(at: now) = described_class.call(now: at)

  def interview(starts_at:, status: :scheduled, time_zone: nil, contacts: [ interviewer ])
    opportunity.interviews.create!(kind: :technical, status:, starts_at:, time_zone:, contacts:)
  end

  def sent(sent_at:, to: [ "sam@acme.example" ], **attributes)
    Email.create!(email_attributes(direction: :sent, from_address: spec_inbox.address, to_addresses: to, sent_at:,
                                   **attributes))
  end

  def incoming(sent_at:, **attributes)
    Email.create!(email_attributes(sent_at:, to_addresses: [ spec_inbox.address ], **attributes))
  end

  # The Inbox's first backfill finished well before now, so mail stored from here on is live.
  def backfilled_earlier = spec_inbox.update!(backfilled_at: now - 30.days)

  describe "Prep" do
    it "is made for a scheduled Interview, due the day before it in its own zone" do
      upcoming = interview(starts_at: Time.utc(2026, 12, 10, 1), time_zone: "America/Los_Angeles")

      sweep

      expect(opportunity.follow_ups.sole).to have_attributes(kind: "prep", source: "interview", interview: upcoming,
                                                             due_on: Date.new(2026, 12, 8), state: "open")
    end

    it "is made once" do
      interview(starts_at: now + 3.days)

      2.times { sweep }

      expect(opportunity.follow_ups.count).to eq(1)
    end

    it "is not made for a proposed Interview" do
      opportunity.interviews.create!(kind: :technical, status: :proposed)

      sweep

      expect(opportunity.follow_ups).to be_empty
    end

    it "moves with a rescheduled Interview" do
      moved = interview(starts_at: now + 3.days)
      sweep

      moved.update!(starts_at: now + 6.days)
      sweep

      expect(opportunity.follow_ups.sole.due_on).to eq(Date.new(2026, 12, 13))
    end

    it "closes when the Interview starts" do
      soon = interview(starts_at: now + 1.hour)
      sweep

      sweep(at: now + 2.hours)

      prep = opportunity.follow_ups.prep.sole
      expect(prep).to have_attributes(state: "done", closed_reason: "interview_started", closed_at: soon.starts_at)
    end

    it "closes as Not needed when the Interview is cancelled" do
      cancelled = interview(starts_at: now + 3.days)
      sweep

      cancelled.update!(status: :cancelled)
      sweep

      expect(opportunity.follow_ups.sole).to have_attributes(state: "not_needed", closed_reason: "interview_cancelled")
    end

    it "closes a reopened one when its Interview is cancelled after the reopen" do
      later = interview(starts_at: now + 3.days)
      sweep
      prep = opportunity.follow_ups.prep.sole
      prep.not_needed!
      prep.reopen!

      later.update!(status: :cancelled)
      sweep

      expect(prep.reload).to have_attributes(state: "not_needed", closed_reason: "interview_cancelled")
    end

    it "leaves a reopened one open when its Interview was already cancelled or had already started" do
      cancelled = interview(starts_at: now + 3.days)
      started = interview(starts_at: now + 1.hour)
      sweep
      cancelled.update!(status: :cancelled)
      sweep(at: now + 2.hours)
      travel 2.hours
      opportunity.follow_ups.prep.each(&:reopen!)

      sweep(at: now + 3.hours)

      expect(opportunity.follow_ups.prep).to all(be_open)
      expect(opportunity.follow_ups.prep.map(&:interview)).to contain_exactly(cancelled, started)
    end

    it "closes a reopened one when its Interview, moved after the reopen, starts" do
      moved = interview(starts_at: now + 1.hour)
      sweep
      sweep(at: now + 2.hours)
      travel 2.hours
      prep = opportunity.follow_ups.prep.sole
      prep.reopen!
      moved.update!(starts_at: now + 1.day)

      sweep(at: now + 2.days)

      expect(prep.reload).to have_attributes(state: "done", closed_reason: "interview_started", closed_at: moved.starts_at)
    end

    it "is made afresh when a cancelled Interview is scheduled again" do
      revived = interview(starts_at: now + 3.days)
      sweep
      revived.update!(status: :cancelled)
      sweep

      revived.update!(status: :scheduled, starts_at: now + 6.days)
      sweep

      expect(opportunity.follow_ups.prep.open.sole).to have_attributes(interview: revived, due_on: Date.new(2026, 12, 13))
      expect(opportunity.follow_ups.prep.not_needed.count).to eq(1)
    end

    it "is made afresh when an Interview that started is moved into the future" do
      moved = interview(starts_at: now + 1.hour)
      sweep
      sweep(at: now + 2.hours)
      travel 2.hours

      moved.update!(starts_at: now + 3.days)
      sweep(at: now + 2.hours)

      expect(opportunity.follow_ups.prep.open.sole.due_on).to eq(Date.new(2026, 12, 10))
      expect(opportunity.follow_ups.prep.done.count).to eq(1)
    end

    it "is not made again once the owner closed it by hand" do
      interview(starts_at: now + 3.days)
      sweep
      opportunity.follow_ups.prep.sole.not_needed!

      sweep

      expect(opportunity.follow_ups.prep.sole).to be_not_needed
    end

    it "stays open when its Interview goes back to having no time" do
      unsettled = interview(starts_at: now + 3.days)
      sweep
      unsettled.update!(status: :proposed, starts_at: nil)

      expect { sweep }.not_to raise_error
      expect(opportunity.follow_ups.prep.sole).to be_open
    end
  end

  describe "Thank-you" do
    it "is made once an Interview has taken place, due the day after it" do
      past = interview(starts_at: now - 3.hours)

      sweep

      expect(opportunity.follow_ups.sole).to have_attributes(kind: "thank_you", source: "interview", interview: past,
                                                             due_on: Date.new(2026, 12, 9), state: "open")
    end

    it "is made for an Interview marked done" do
      interview(starts_at: now - 1.day, status: :done)

      2.times { sweep }

      expect(opportunity.follow_ups.thank_you.count).to eq(1)
    end

    it "is not made before the Interview, or for a cancelled one" do
      interview(starts_at: now + 1.hour)
      interview(starts_at: now - 1.hour, status: :cancelled)

      sweep

      expect(opportunity.follow_ups.thank_you).to be_empty
    end

    it "closes when the owner mails anyone in that Interview within 2 days" do
      past = interview(starts_at: now - 3.hours)
      sweep
      note = sent(sent_at: now - 1.hour, to: [ "Sam@Acme.example" ])

      sweep

      expect(opportunity.follow_ups.thank_you.sole).to have_attributes(state: "done", closed_reason: "thank_you_sent",
                                                                       closed_by_email: note, closed_at: note.sent_at)
      expect(past.reload).to be_scheduled
    end

    it "stays open for mail to someone else, from someone else, or more than 2 days after" do
      interview(starts_at: now - 47.hours)
      sent(sent_at: now - 1.hour, to: [ "jo@elsewhere.example" ])
      incoming(sent_at: now - 1.hour, from_address: "sam@acme.example")
      sent(sent_at: now + 2.hours)

      sweep
      sweep(at: now + 3.hours)

      expect(opportunity.follow_ups.thank_you.sole).to be_open
    end

    it "is made already closed when the thank-you was sent before the sweep saw the Interview" do
      interview(starts_at: now - 5.hours)
      note = sent(sent_at: now - 1.hour, cc_addresses: [ "sam@acme.example" ], to: [])

      sweep

      expect(opportunity.follow_ups.thank_you.sole).to have_attributes(state: "done", closed_by_email: note)
    end

    it "closes as Not needed when the Interview is cancelled after all" do
      past = interview(starts_at: now - 3.hours)
      sweep

      past.update!(status: :cancelled)
      sweep

      expect(opportunity.follow_ups.sole).to have_attributes(state: "not_needed", closed_reason: "interview_cancelled")
    end
  end

  describe "Reply owed" do
    let(:ask) { incoming(sent_at: now - 1.day, message_id: "<ask@acme.example>", thread_key: "<root@acme.example>") }
    let!(:reply_owed) do
      opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: now.to_date, source: :email, email: ask)
    end

    it "closes when the owner sends a message in the same thread after the ask" do
      reply = sent(sent_at: now - 2.hours, thread_key: "<root@acme.example>")

      sweep

      expect(reply_owed.reload).to have_attributes(state: "done", closed_reason: "reply_sent", closed_by_email: reply,
                                                   closed_at: reply.sent_at)
    end

    it "closes on a reply linked by its headers alone" do
      reply = sent(sent_at: now - 2.hours, in_reply_to: "<ask@acme.example>")

      sweep

      expect(reply_owed.reload.closed_by_email).to eq(reply)
    end

    it "stays open for the owner's earlier message in that thread, or a message in another thread" do
      sent(sent_at: now - 2.days, thread_key: "<root@acme.example>")
      sent(sent_at: now - 2.hours, thread_key: "<other@acme.example>")
      incoming(sent_at: now - 2.hours, thread_key: "<root@acme.example>")

      sweep

      expect(reply_owed.reload).to be_open
    end

    it "is not closed again once the owner reopened it" do
      sent(sent_at: now - 2.hours, thread_key: "<root@acme.example>")
      sweep
      reply_owed.reload.reopen!

      sweep

      expect(reply_owed.reload).to be_open
    end

    it "closes a reopened one on a reply read after the reopen" do
      sent(sent_at: now - 2.hours, thread_key: "<root@acme.example>")
      sweep
      reply_owed.reload.reopen!

      travel 1.hour
      later = sent(sent_at: now + 1.hour, thread_key: "<root@acme.example>")
      sweep(at: now + 1.hour)

      expect(reply_owed.reload).to have_attributes(state: "done", closed_by_email: later)
    end
  end

  it "leaves Deadlines and Own Follow-ups to other rules" do
    backfilled_earlier
    source = incoming(sent_at: now - 1.day, thread_key: "<root@acme.example>")
    deadline = opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: now.to_date - 20, source: :email,
                                              email: source)
    own = opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: now.to_date - 20)
    sent(sent_at: now - 1.hour, thread_key: "<root@acme.example>")

    sweep

    expect([ deadline.reload, own.reload ]).to all(be_open)
  end

  describe "backfill" do
    it "closes the closing rules over backfilled sent mail first" do
      ask = incoming(sent_at: now - 40.days, thread_key: "<root@acme.example>")
      reply_owed = opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: now.to_date - 39,
                                                  source: :email, email: ask)
      reply = sent(sent_at: now - 39.days, thread_key: "<root@acme.example>")

      sweep

      expect(reply_owed.reload).to have_attributes(state: "done", closed_reason: "reply_sent", closed_by_email: reply)
    end

    it "closes anything from it still open and due more than 14 days ago as Not needed" do
      old = incoming(sent_at: now - 40.days)
      stale = opportunity.follow_ups.create!(kind: :deadline, what: "Old form", due_on: now.to_date - 15, source: :email, email: old)
      recent = opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: now.to_date - 14, source: :email,
                                              email: incoming(sent_at: now - 15.days))

      sweep

      expect(stale.reload).to have_attributes(state: "not_needed", closed_reason: "stale_backfill", closed_by_email: nil)
      expect(recent.reload).to be_open
    end

    it "counts the 14 days from when the backfill finished" do
      old = incoming(sent_at: now - 40.days, created_at: now - 11.days)
      spec_inbox.update!(backfilled_at: now - 10.days)
      kept = opportunity.follow_ups.create!(kind: :deadline, what: "Form", due_on: now.to_date - 20, source: :email, email: old)

      sweep

      expect(kept.reload).to be_open
    end

    it "leaves Follow-ups from mail read after the backfill open however overdue" do
      backfilled_earlier
      live = opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: now.to_date - 20, source: :email,
                                            email: incoming(sent_at: now - 21.days))

      sweep

      expect(live.reload).to be_open
    end

    it "treats the catch-up after a Paused Inbox resumes as a backfill, leaving mail read before the pause alone" do
      spec_inbox.update!(backfilled_at: now - 90.days)
      live = opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: now.to_date - 60, source: :email,
                                            email: incoming(sent_at: now - 61.days, created_at: now - 61.days))
      spec_inbox.update!(paused_at: now - 50.days)
      spec_inbox.resume!
      spec_inbox.update!(backfill_from: now - 2.days)
      caught_up = incoming(sent_at: now - 40.days, created_at: now - 2.days)
      spec_inbox.update!(backfilled_at: now - 1.day)
      stale = opportunity.follow_ups.create!(kind: :deadline, what: "Old form", due_on: now.to_date - 30, source: :email,
                                             email: caught_up)

      sweep

      expect(stale.reload).to have_attributes(state: "not_needed", closed_reason: "stale_backfill")
      expect(live.reload).to be_open
    end

    it "makes no Prep or Thank-you for Interviews more than 2 days past" do
      interview(starts_at: now - 49.hours)
      interview(starts_at: now - 50.days, status: :done)

      sweep

      expect(opportunity.follow_ups).to be_empty
    end
  end

  it "leaves open Follow-ups whose Email or Interview is gone" do
    interview(starts_at: now - 3.hours)
    sweep
    reply_owed = opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: now.to_date - 30,
                                                source: :email, email: incoming(sent_at: now - 40.days))
    opportunity.interviews.sole.destroy!
    reply_owed.email.destroy!

    sweep

    expect(opportunity.follow_ups.reload).to all(be_open)
  end

  it "makes no Prep or Thank-you on an Opportunity at a final Stage" do
    interview(starts_at: now + 1.day)
    interview(starts_at: now - 1.hour)
    StageChanges.by_hand!(opportunity, :rejected)

    sweep

    expect(opportunity.follow_ups).to be_empty
  end
end
