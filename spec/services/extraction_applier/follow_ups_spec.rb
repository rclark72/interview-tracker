require "rails_helper"

# The LLM-made rows of the Follow-up kinds table (release one spec, section 10), applied from
# canned answers: Reply owed and Deadline with their dedup, and Deadlines an incoming Email says
# are done.
RSpec.describe ExtractionApplier, "Follow-ups" do
  let!(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }
  let(:opportunity) { Opportunity.start!(stage: :screening, company: acme) }

  # Thursday 3 December 2026, 20:00 in California: already Friday in UTC.
  let(:thursday_evening) { Time.new(2026, 12, 3, 20, 0, 0, "-08:00") }

  def email(sent_at: thursday_evening, thread_key: nil, **attributes)
    message_id = "<#{SecureRandom.uuid}@acme.example>"
    Email.create!(email_attributes(message_id:, thread_key: thread_key || message_id, raw_source: "From: jo@acme.example\r\n\r\nHi",
                                   to_addresses: [ spec_inbox.address ], sent_at:,
                                   time_zone_offset: sent_at.formatted_offset, **attributes))
  end

  def ask(kind: "reply_owed", what: "Send times for a call", due_on: nil, confidence: "high")
    { "kind" => kind, "what" => what, "due_on" => due_on, "supporting_sentence" => "Could you send times?",
      "confidence" => confidence }
  end

  def done(follow_up, confidence: "high")
    { "id" => follow_up.id.to_s, "supporting_sentence" => "We received your submission.", "confidence" => confidence }
  end

  def apply(to:, follow_ups: [], completed: [], stage_change: nil, match: opportunity.id)
    entry = {
      "match" => { "id" => match.to_s, "confidence" => "high" },
      "company" => { "name" => "Acme", "domain" => "acme.example" }, "agency" => { "name" => nil, "domain" => nil },
      "role" => ExtractionApplier::ROLE_FIELDS.keys.index_with(nil), "stage_change" => stage_change,
      "participants" => [], "interviews" => [], "follow_ups" => follow_ups, "completed_follow_ups" => completed
    }
    extraction = Extraction.create!(email: to, kind: :main, provider: "anthropic", model: "claude-haiku-5-5",
                                    prompt_version: Extraction::Prompt::VERSION, input: "x",
                                    candidate_ids: match == "new" ? [] : [ match ], candidate_source: :shortlist,
                                    answer: { "relevant" => true, "reason" => "About the role.", "opportunities" => [ entry ] })
    described_class.call(extraction)
  end

  describe "Reply owed" do
    it "is due on the date asked" do
      ask_email = email

      apply(to: ask_email, follow_ups: [ ask(due_on: "2026-12-08") ])

      expect(opportunity.follow_ups.sole).to have_attributes(kind: "reply_owed", what: "Send times for a call",
                                                             due_on: Date.new(2026, 12, 8), source: "email",
                                                             email: ask_email, state: "open")
    end

    it "is due 1 working day after the Email, by the Email's own date" do
      apply(to: email, follow_ups: [ ask ])

      expect(opportunity.follow_ups.sole.due_on).to eq(Date.new(2026, 12, 4))
    end

    it "skips the weekend" do
      apply(to: email(sent_at: Time.new(2026, 12, 4, 10, 0, 0, "-08:00")), follow_ups: [ ask ])

      expect(opportunity.follow_ups.sole.due_on).to eq(Date.new(2026, 12, 7))
    end

    it "keeps the open one when the same thread asks again" do
      first = email
      apply(to: first, follow_ups: [ ask ])

      apply(to: email(thread_key: first.thread_key, sent_at: thursday_evening + 1.day), follow_ups: [ ask(what: "Times, please") ])

      expect(opportunity.follow_ups.sole).to have_attributes(what: "Send times for a call", email: first)
    end

    it "is added again for an ask in another thread" do
      apply(to: email, follow_ups: [ ask ])

      apply(to: email, follow_ups: [ ask(what: "Send references") ])

      expect(opportunity.follow_ups.open.map(&:what)).to contain_exactly("Send times for a call", "Send references")
    end

    it "is added again in the same thread once the earlier one closed" do
      first = email
      apply(to: first, follow_ups: [ ask ])
      opportunity.follow_ups.sole.done!

      apply(to: email(thread_key: first.thread_key), follow_ups: [ ask(what: "And one more thing") ])

      expect(opportunity.follow_ups.open.sole.what).to eq("And one more thing")
    end
  end

  describe "Deadline" do
    it "is due on its stated date" do
      apply(to: email, follow_ups: [ ask(kind: "deadline", what: "Return the take-home", due_on: "2026-12-10") ])

      expect(opportunity.follow_ups.sole).to have_attributes(kind: "deadline", what: "Return the take-home",
                                                             due_on: Date.new(2026, 12, 10), source: "email")
    end

    it "with no date is a Reply owed" do
      apply(to: email, follow_ups: [ ask(kind: "deadline", what: "Fill in the form") ])

      expect(opportunity.follow_ups.sole).to have_attributes(kind: "reply_owed", due_on: Date.new(2026, 12, 4))
    end

    it "is not added when an open Deadline on the Opportunity has the same date" do
      apply(to: email, follow_ups: [ ask(kind: "deadline", what: "Return the take-home", due_on: "2026-12-10") ])

      apply(to: email, follow_ups: [ ask(kind: "deadline", what: "Submit the take-home", due_on: "2026-12-10"),
                                     ask(kind: "deadline", what: "Sign the NDA", due_on: "2026-12-11") ])

      expect(opportunity.follow_ups.map(&:what)).to contain_exactly("Return the take-home", "Sign the NDA")
    end

    it "is closed as done when an incoming Email says it was done" do
      apply(to: email, follow_ups: [ ask(kind: "deadline", what: "Return the take-home", due_on: "2026-12-10") ])
      deadline = opportunity.follow_ups.sole
      receipt = email(sent_at: thursday_evening + 2.days)

      apply(to: receipt, completed: [ done(deadline) ])

      expect(deadline.reload).to have_attributes(state: "done", closed_reason: "deadline_done", closed_by_email: receipt,
                                                 closed_at: receipt.sent_at)
    end

    it "is only closed on the Opportunity the answer is about" do
      other = Opportunity.start!(stage: :screening)
      deadline = other.follow_ups.create!(kind: :deadline, what: "Form", due_on: Date.new(2026, 12, 10), source: :by_hand)

      apply(to: email, completed: [ done(deadline) ])

      expect(deadline.reload).to be_open
    end
  end

  it "never raises a Flag for a Follow-up, at any confidence" do
    expect { apply(to: email, follow_ups: [ ask(confidence: "low") ]) }.not_to change(Flag, :count)
    expect(opportunity.follow_ups.count).to eq(1)
  end

  it "adds none to an Opportunity the same Email moves to a final Stage" do
    apply(to: email, follow_ups: [ ask ], stage_change: { "stage" => "rejected", "supporting_sentence" => "No.",
                                                          "confidence" => "high" })

    expect(opportunity.follow_ups).to be_empty
  end

  it "adds them to a new Opportunity the Email starts" do
    started = apply(to: email, follow_ups: [ ask ], match: "new").sole

    expect(started.follow_ups.sole.kind).to eq("reply_owed")
  end
end
