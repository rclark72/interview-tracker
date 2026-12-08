require "rails_helper"

# The Deadline row's second way to close (release one spec, sections 8 and 10): the owner's sent
# message goes through the narrow sent-mail call while its Opportunity has an open Deadline, when
# it is in a thread linked to that Opportunity or goes to its Company, Agency, Contacts or an ATS.
RSpec.describe SentMailDeadlines do
  let!(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }
  let!(:hunters) { Agency.new(name: "Hunters").tap { _1.add_domain("hunters.example") }.tap(&:save!) }
  let(:opportunity) { Opportunity.start!(stage: :interviewing, company: acme, agency: hunters) }
  let(:asked_at) { Time.utc(2026, 12, 3, 9) }
  let(:ask) do
    Email.create!(email_attributes(sent_at: asked_at, thread_key: "<take-home@acme.example>")).tap do
      OpportunityEmail.create!(opportunity:, email: _1)
    end
  end
  let!(:deadline) do
    opportunity.follow_ups.create!(kind: :deadline, what: "Return the take-home", due_on: Date.new(2026, 12, 10),
                                   source: :email, email: ask)
  end

  def sent(to: [], thread_key: "<#{SecureRandom.uuid}@home.example>", sent_at: asked_at + 1.day, raw: true)
    Email.create!(email_attributes(direction: :sent, from_address: spec_inbox.address, to_addresses: to, thread_key:,
                                   sent_at:, raw_source: ("From: owner@home.example\r\n\r\nAttached." if raw)))
  end

  def pending_pairs = described_class.pending.map { |email, opp| [ email, opp ] }

  describe ".pending" do
    it "finds sent mail in a linked thread, or to the Company, Agency, a Contact or an ATS" do
      in_thread = sent(thread_key: "<take-home@acme.example>")
      to_company = sent(to: [ "jo@acme.example" ])
      to_agency = sent(to: [ "Pat@Hunters.example" ])
      Contact.create!(name: "Kim").tap { _1.addresses.create!(address: "kim@gmail.com") }
             .then { Participant.create!(contact: _1, opportunity:, part: :recruiter) }
      to_contact = sent(to: [ "kim@gmail.com" ])
      to_ats = sent(to: [ "no-reply@us.greenhouse.io" ])
      sent(to: [ "friend@gmail.com" ])

      expect(pending_pairs).to contain_exactly(*[ in_thread, to_company, to_agency, to_contact, to_ats ].map { [ _1, opportunity ] })
    end

    it "skips mail sent before the Deadline was asked for, and incoming mail" do
      sent(to: [ "jo@acme.example" ], sent_at: asked_at - 1.hour)
      Email.create!(email_attributes(from_address: "jo@acme.example", to_addresses: [ spec_inbox.address ], sent_at: asked_at + 1.day))

      expect(described_class.pending).to be_empty
    end

    it "skips Opportunities with no open Deadline" do
      sent(to: [ "jo@acme.example" ])
      deadline.done!

      expect(described_class.pending).to be_empty
    end

    it "skips mail already checked with the model and prompt in use" do
      llm_setting
      email = sent(to: [ "jo@acme.example" ])
      Extraction.create!(email:, opportunity:, kind: :sent_mail, provider: "anthropic", model: "claude-haiku-5-5",
                         prompt_version: Extraction::Prompt::VERSION, input: "x", answer: { "completed_follow_ups" => [] })

      expect(described_class.pending).to be_empty
    end

    it "waits for the message's text" do
      sent(to: [ "jo@acme.example" ], raw: false)

      expect(described_class.pending).to be_empty
      expect(described_class.needing_source(spec_inbox)).to eq([ Email.sent.sole ])
    end
  end

  describe ".pending, for given sent mail" do
    it "says which Opportunities one message still waits to be checked against" do
      llm_setting
      waiting = sent(to: [ "jo@acme.example" ])
      unrelated = sent(to: [ "friend@gmail.com" ])
      early = sent(to: [ "jo@acme.example" ], sent_at: asked_at - 1.hour)
      checked = sent(to: [ "jo@acme.example" ])
      Extraction.create!(email: checked, opportunity:, kind: :sent_mail, provider: "anthropic", model: "claude-haiku-5-5",
                         prompt_version: Extraction::Prompt::VERSION, input: "x", answer: { "completed_follow_ups" => [] })
      other = Opportunity.start!(stage: :interviewing, company: acme)

      other.follow_ups.create!(kind: :deadline, what: "Call back", due_on: Date.new(2026, 12, 10), source: :by_hand)

      expect(described_class.pending(Email.where(id: waiting.id))).to eq([ [ waiting, opportunity ] ])
      expect(described_class.pending(Email.where(id: [ unrelated, early, checked ].map(&:id)))).to be_empty
    end
  end

  describe ".check" do
    before { llm_setting }

    it "closes the Deadlines the call reports done, linked to the sent message" do
      email = sent(to: [ "jo@acme.example" ])
      other = opportunity.follow_ups.create!(kind: :deadline, what: "Sign the NDA", due_on: Date.new(2026, 12, 12),
                                             source: :by_hand)
      stub_anthropic(anthropic_body({ "completed_follow_ups" => [
        { "id" => deadline.id.to_s, "supporting_sentence" => "Attached is my take-home.", "confidence" => "low" }
      ] }))

      expect { described_class.check(email, opportunity, calls: ExtractionCall.new) }.not_to change(Flag, :count)

      expect(deadline.reload).to have_attributes(state: "done", closed_reason: "deadline_done", closed_by_email: email,
                                                 closed_at: email.sent_at)
      expect(other.reload).to be_open
      expect(anthropic_request_body.to_json).to include("Return the take-home", "Sign the NDA")
      expect(email.extractions.sole).to have_attributes(kind: "sent_mail", opportunity:)
    end

    it "does nothing once no Deadline is open" do
      email = sent(to: [ "jo@acme.example" ])
      deadline.done!

      expect(described_class.check(email, opportunity, calls: ExtractionCall.new)).to be_nil
      expect(Extraction.count).to eq(0)
    end
  end
end
