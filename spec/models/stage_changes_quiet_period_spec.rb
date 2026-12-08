require "rails_helper"

# When an Opportunity's Quiet period runs out it becomes Ghosted (release one spec, section 11).
# Each example starts an Opportunity from an incoming Email at `start`, then travels in time.
RSpec.describe StageChanges, ".sweep_quiet_periods!" do
  include ActiveSupport::Testing::TimeHelpers

  let(:start) { Time.utc(2026, 9, 1, 12) }

  # The Inbox's first backfill finished before anything below happened, so every move is live.
  before { spec_inbox.update!(backfilled_at: start - 1.day) }

  def sweep(at:)
    travel_to(at) { described_class.sweep_quiet_periods!(now: at) }
  end

  def incoming(sent_at:, **attributes)
    Email.create!(email_attributes(sent_at:, to_addresses: [ spec_inbox.address ], **attributes))
  end

  def sent(sent_at:)
    Email.create!(email_attributes(direction: :sent, from_address: spec_inbox.address,
                                   to_addresses: [ "jo@acme.example" ], sent_at:))
  end

  def started(stage)
    first = incoming(sent_at: start)
    Opportunity.start!(stage:, cause: :email, email: first, at: start).tap { _1.emails << first }
  end

  describe "running out" do
    it "moves an Applied Opportunity to Ghosted 30 days after it last heard from them" do
      opportunity = started(:applied)

      sweep(at: start + 30.days - 1.minute)
      expect(opportunity.reload.stage).to eq("applied")

      sweep(at: start + 30.days + 1.minute)
      expect(opportunity.reload.stage).to eq("ghosted")
      expect(opportunity.stage_changes.last).to have_attributes(from_stage: "applied", to_stage: "ghosted",
                                                                cause: "quiet_period", changed_at: start + 30.days)
    end

    it "counts from the Opportunity's start when nothing has come in from them" do
      application = sent(sent_at: start)
      opportunity = Opportunity.start!(stage: :applied, cause: :email, email: application, at: start)
      opportunity.emails << application

      sweep(at: start + 30.days)

      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "uses each Stage's own Quiet period, as set in Settings" do
      Setting.current.update!(screening_quiet_days: 21)
      screening = started(:screening)
      offer = started(:offer)

      sweep(at: start + 11.days)
      expect([ screening.reload.stage, offer.reload.stage ]).to eq(%w[screening ghosted])

      sweep(at: start + 21.days)
      expect(screening.reload.stage).to eq("ghosted")
    end

    it "never ghosts a Prospect, however long it waits" do
      prospect = started(:prospect)

      sweep(at: start + 1.year)

      expect(prospect.reload.stage).to eq("prospect")
    end
  end

  describe "what restarts the clock" do
    it "restarts on an incoming Email related to the Opportunity" do
      opportunity = started(:screening)
      opportunity.emails << incoming(sent_at: start + 10.days)

      sweep(at: start + 15.days)
      expect(opportunity.reload.stage).to eq("screening")

      sweep(at: start + 24.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "does not restart on the owner's sent mail" do
      opportunity = started(:screening)
      opportunity.emails << sent(sent_at: start + 10.days)

      sweep(at: start + 14.days)

      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "restarts on a Stage change made by hand" do
      opportunity = started(:applied)
      travel_to(start + 20.days) { StageChanges.by_hand!(opportunity, :screening) }

      sweep(at: start + 30.days)
      expect(opportunity.reload.stage).to eq("screening")

      sweep(at: start + 34.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "restarts when a scheduled Interview takes place, counting from its time" do
      opportunity = started(:interviewing)
      opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: start + 10.days)

      sweep(at: start + 15.days)
      expect(opportunity.reload.stage).to eq("interviewing")

      sweep(at: start + 24.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "restarts when an Interview marked done took place, counting from its time" do
      opportunity = started(:interviewing)
      opportunity.interviews.create!(kind: :onsite, status: :done, starts_at: start + 10.days)

      sweep(at: start + 15.days)
      expect(opportunity.reload.stage).to eq("interviewing")

      sweep(at: start + 24.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "holds off while a scheduled Interview is still ahead" do
      opportunity = started(:interviewing)
      opportunity.interviews.create!(kind: :onsite, status: :scheduled, starts_at: start + 30.days)

      sweep(at: start + 29.days)

      expect(opportunity.reload.stage).to eq("interviewing")
    end

    it "does not restart on a proposed or a cancelled Interview" do
      opportunity = started(:interviewing)
      opportunity.interviews.create!(kind: :technical, status: :proposed)
      opportunity.interviews.create!(kind: :technical, status: :cancelled, starts_at: start + 10.days)

      sweep(at: start + 14.days)

      expect(opportunity.reload.stage).to eq("ghosted")
    end
  end

  describe "the pause for the owner's open asks" do
    def ask(opportunity, kind, sent_at:)
      email = incoming(sent_at:)
      opportunity.emails << email
      opportunity.follow_ups.create!(kind:, what: "Send times", due_on: sent_at.to_date + 1, source: :email, email:)
    end

    it "pauses while a Reply owed is open, and restarts when it closes" do
      opportunity = started(:screening)
      reply_owed = ask(opportunity, :reply_owed, sent_at: start + 1.day)

      sweep(at: start + 60.days)
      expect(opportunity.reload.stage).to eq("screening")

      travel_to(start + 61.days) { reply_owed.done! }
      sweep(at: start + 74.days)
      expect(opportunity.reload.stage).to eq("screening")

      sweep(at: start + 75.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "pauses while a Deadline is open, and restarts only when the last open ask closes" do
      opportunity = started(:offer)
      deadline = ask(opportunity, :deadline, sent_at: start + 1.day)
      reply_owed = ask(opportunity, :reply_owed, sent_at: start + 2.days)

      travel_to(start + 20.days) { deadline.done! }
      sweep(at: start + 40.days)
      expect(opportunity.reload.stage).to eq("offer")

      travel_to(start + 40.days) { reply_owed.not_needed! }
      sweep(at: start + 49.days)
      expect(opportunity.reload.stage).to eq("offer")

      sweep(at: start + 50.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "is not paused by the owner's other Follow-ups" do
      opportunity = started(:screening)
      opportunity.follow_ups.add_by_hand!(what: "Research the team", due_on: start.to_date + 3)

      sweep(at: start + 14.days)

      expect(opportunity.reload.stage).to eq("ghosted")
    end
  end

  describe "the Flag" do
    it "flags a move to Ghosted for the owner to confirm or undo" do
      opportunity = started(:interviewing)

      sweep(at: start + 15.days)

      expect(Flag.sole).to have_attributes(record: opportunity, reason: "quiet_period", change_kind: "stage",
                                           field_name: "stage", before_value: "interviewing", after_value: "ghosted",
                                           email: nil, state: "open")
    end

    it "flags each move once" do
      started(:interviewing)

      sweep(at: start + 15.days)
      sweep(at: start + 16.days)

      expect(Flag.count).to eq(1)
    end

    it "is undone by a hand Stage change, which restarts the clock" do
      opportunity = started(:interviewing)
      sweep(at: start + 15.days)

      travel_to(start + 16.days) { Flag.sole.undo! }
      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.last).to have_attributes(to_stage: "interviewing", cause: "by_hand")

      sweep(at: start + 29.days)
      expect(opportunity.reload.stage).to eq("interviewing")

      sweep(at: start + 30.days)
      expect(opportunity.reload.stage).to eq("ghosted")
    end
  end

  describe "the first backfill" do
    it "does not flag a move whose Quiet period ran out before the first backfill finished" do
      spec_inbox.update!(backfilled_at: start + 40.days, first_backfilled_at: start + 40.days)
      opportunity = started(:applied)

      sweep(at: start + 40.days)

      expect(opportunity.reload.stage).to eq("ghosted")
      expect(Flag.count).to eq(0)
    end

    it "does not flag a move before any Inbox has finished its first backfill" do
      spec_inbox.update!(backfilled_at: nil, first_backfilled_at: nil)
      opportunity = started(:applied)

      sweep(at: start + 40.days)

      expect(opportunity.reload.stage).to eq("ghosted")
      expect(Flag.count).to eq(0)
    end

    it "dates the first backfill from the earliest Inbox to finish one, not from one added later" do
      spec_inbox.update!(backfilled_at: start + 10.days)
      Inbox.create!(provider: :gmail, address: "owner@gmail.example", backfilled_at: start + 40.days)
      started(:applied)

      sweep(at: start + 40.days)

      expect(Flag.sole).to have_attributes(reason: "quiet_period")
    end

    it "does not flag a move made by a later Inbox's backfill, on an Opportunity with mail it read" do
      added = Inbox.create!(provider: :gmail, address: "owner@gmail.example")
      first = Email.create!(email_attributes(inbox: added, sent_at: start, to_addresses: [ added.address ],
                                             created_at: start + 39.days))
      opportunity = Opportunity.start!(stage: :applied, cause: :email, email: first, at: start).tap { _1.emails << first }
      added.update!(backfilled_at: start + 40.days)

      sweep(at: start + 40.days)

      expect(opportunity.reload.stage).to eq("ghosted")
      expect(Flag.count).to eq(0)
    end

    it "is not restarted by the backfill rule closing an old ask, so the move dates from the history and has no Flag" do
      backfill_done = start + 50.days
      opportunity = travel_to(backfill_done - 1.hour) do
        started(:screening).tap do |screening|
          ask = incoming(sent_at: start + 1.day)
          screening.emails << ask
          screening.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: start.to_date + 2, source: :email,
                                       email: ask)
        end
      end
      spec_inbox.update!(backfilled_at: backfill_done)

      travel_to(backfill_done + 1.hour) { FollowUpSweep.call(now: Time.current) }
      expect(opportunity.follow_ups.sole).to have_attributes(state: "not_needed", closed_reason: "stale_backfill")

      sweep(at: backfill_done + 2.hours)

      expect(opportunity.reload.stage).to eq("ghosted")
      expect(opportunity.stage_changes.last.changed_at).to eq(start + 15.days)
      expect(Flag.count).to eq(0)
    end

    it "flags a move from backfilled mail whose Quiet period ran out after the backfill finished" do
      spec_inbox.update!(backfilled_at: start + 10.days)
      started(:applied)

      sweep(at: start + 40.days)

      expect(Flag.sole).to have_attributes(reason: "quiet_period")
    end
  end
end
