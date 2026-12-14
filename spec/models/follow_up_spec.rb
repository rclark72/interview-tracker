require "rails_helper"

# The Follow-up record (release one spec, sections 3 and 10): a step the owner owes on an
# Opportunity, closed by hand as Done or Not needed, or by itself; any close can be reopened.
RSpec.describe FollowUp do
  let(:opportunity) { Opportunity.start!(stage: :applied) }

  describe "Own, added by hand" do
    it "starts open with the due date the owner set, and never closes by itself" do
      own = opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: Date.new(2026, 12, 10))

      expect(own).to have_attributes(kind: "own", source: "by_hand", state: "open", what: "Send portfolio",
                                     due_on: Date.new(2026, 12, 10))
      expect(opportunity.follow_ups.open).to eq([ own ])
    end

    it "needs what is owed" do
      expect { opportunity.follow_ups.add_by_hand!(what: "", due_on: nil) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "closing by hand" do
    let(:follow_up) { opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil) }

    it "closes as Done" do
      follow_up.done!

      expect(follow_up.reload).to have_attributes(state: "done", closed_reason: "by_hand", closed_by_email: nil)
      expect(follow_up.closed_at).to be_present
      expect(opportunity.follow_ups.open).to be_empty
    end

    it "closes as Not needed" do
      follow_up.not_needed!

      expect(follow_up.reload).to have_attributes(state: "not_needed", closed_reason: "by_hand")
    end

    it "keeps closed Follow-ups on the Opportunity" do
      follow_up.done!

      expect(opportunity.follow_ups.closed).to eq([ follow_up ])
    end
  end

  describe "an automatic close" do
    let(:reply) do
      Email.create!(email_attributes(direction: :sent, from_address: spec_inbox.address, sent_at: Time.utc(2026, 12, 4)))
    end
    let(:follow_up) { opportunity.follow_ups.add_by_hand!(what: "Send times", due_on: nil) }

    it "says which Email closed it" do
      follow_up.close!(:done, reason: :reply_sent, email: reply, at: reply.sent_at)

      expect(follow_up.reload).to have_attributes(state: "done", closed_reason: "reply_sent", closed_by_email: reply,
                                                  closed_at: reply.sent_at)
    end

    it "can be reopened" do
      follow_up.close!(:done, reason: :reply_sent, email: reply)

      follow_up.reopen!

      expect(follow_up.reload).to have_attributes(state: "open", closed_reason: nil, closed_by_email: nil, closed_at: nil)
    end

    it "leaves an already closed Follow-up as it was" do
      follow_up.not_needed!

      expect(follow_up.close!(:done, reason: :reply_sent, email: reply)).to be_nil
      expect(follow_up.reload).to have_attributes(state: "not_needed", closed_reason: "by_hand")
    end
  end

  describe "when the Opportunity reaches a final Stage" do
    let!(:own) { opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil) }
    let!(:finished) { opportunity.follow_ups.add_by_hand!(what: "Call back", due_on: nil).tap(&:done!) }

    it "closes every open Follow-up as Not needed, linked to the Email that moved it" do
      rejection = Email.create!(email_attributes(sent_at: Time.utc(2026, 12, 5)))

      StageChanges.read_from_email(opportunity, :rejected, email: rejection)

      expect(own.reload).to have_attributes(state: "not_needed", closed_reason: "final_stage", closed_by_email: rejection,
                                            closed_at: rejection.sent_at)
      expect(finished.reload).to have_attributes(state: "done", closed_reason: "by_hand")
    end

    it "closes them when the owner withdraws by hand too" do
      StageChanges.by_hand!(opportunity, :withdrawn)

      expect(own.reload).to have_attributes(state: "not_needed", closed_reason: "final_stage", closed_by_email: nil)
    end

    it "leaves them open on a move to another open Stage" do
      StageChanges.by_hand!(opportunity, :screening)

      expect(own.reload).to be_open
    end
  end

  it "rejects unknown kinds, sources and states" do
    expect(described_class.new(opportunity:, kind: "chore", source: "by_hand", what: "x")).not_to be_valid
    expect(described_class.new(opportunity:, kind: "own", source: "rumour", what: "x")).not_to be_valid
  end

  describe "when the record it came from goes" do
    let(:email) { Email.create!(email_attributes(sent_at: Time.utc(2026, 12, 4))) }

    it "stays, closed, when its Email goes, and can still be reopened" do
      follow_up = opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", source: :email, email:)
      follow_up.close!(:done, reason: :reply_sent, email:)

      email.destroy!

      expect(follow_up.reload).to have_attributes(state: "done", email: nil, closed_by_email: nil)
      expect { follow_up.reopen! }.not_to raise_error
    end

    it "stays, closed, when its Interview goes" do
      interview = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 10))
      prep = opportunity.follow_ups.create!(kind: :prep, what: "Prepare", source: :interview, interview:)
      prep.done!

      interview.destroy!

      expect(prep.reload).to have_attributes(state: "done", interview: nil)
    end
  end

  it "goes with its Opportunity" do
    opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil)

    expect { opportunity.destroy! }.to change(described_class, :count).by(-1)
  end

  describe "overdue" do
    let(:today) { Date.new(2026, 12, 8) }

    it "is an open Follow-up due before today" do
      late = opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: today - 1)
      due_today = opportunity.follow_ups.add_by_hand!(what: "Send references", due_on: today)
      undated = opportunity.follow_ups.add_by_hand!(what: "Read the blog", due_on: nil)
      closed = opportunity.follow_ups.add_by_hand!(what: "Book the call", due_on: today - 2).tap(&:done!)

      expect(late.overdue?(today)).to be(true)
      expect([ due_today, undated, closed ].map { _1.overdue?(today) }).to all(be(false))
      expect(FollowUp.overdue(today)).to eq([ late ])
    end
  end
end
