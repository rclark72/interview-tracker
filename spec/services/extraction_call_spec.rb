require "rails_helper"

RSpec.describe ExtractionCall do
  include CalendarInviteSpecHelpers

  let!(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }

  def plain_email(**attributes)
    raw = file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")
    Email.create!(email_attributes(raw_source: raw, from_address: "jo@acme.example",
                                   to_addresses: [ "owner@home.example" ], **attributes))
  end

  def valid_main_answer(match: "new", **overrides)
    {
      "relevant" => true, "reason" => "A recruiter writes about a role.",
      "opportunities" => [ {
        "match" => { "id" => match, "confidence" => "high" },
        "company" => { "name" => "Acme", "domain" => "acme.example" },
        "agency" => { "name" => nil, "domain" => nil },
        "role" => { "title" => "", "level" => "", "location" => "", "remote" => "", "employment_type" => nil,
                    "compensation" => "", "posting_link" => "", "other_details" => "" },
        "stage_change" => nil, "participants" => [], "interviews" => [], "follow_ups" => [],
        "completed_follow_ups" => []
      }.merge(overrides) ]
    }
  end

  before { llm_setting }

  describe ".main" do
    it "stores a schema-valid answer from the recorded call, with the shortlist it was given" do
      opportunity = Opportunity.start!(stage: :applied, company: acme, role_title: "Staff Engineer")
      Opportunity.start!(company: Company.create!(name: "Initech"))
      email = plain_email
      stub_anthropic(recorded_answer("anthropic_acme_screen", candidate: opportunity.id))

      extraction = described_class.main(email)

      expect(extraction).to be_persisted
      expect(extraction).to have_attributes(
        kind: "main", candidate_ids: [ opportunity.id ], candidate_source: "shortlist",
        provider: "anthropic", model: "claude-haiku-5-5", prompt_version: Extraction::Prompt::VERSION,
        preparer_version: EmailPreparer::VERSION, input_tokens: 1874, output_tokens: 312, error: nil
      )
      expect(extraction.duration_ms).to be >= 0
      expect(extraction.answered?).to be(true)
      expect(Extraction::Schema.errors(extraction.answer, Extraction::Schema::MAIN)).to be_empty
      expect(extraction.answer.dig("opportunities", 0, "match")).to eq("id" => opportunity.id.to_s, "confidence" => "high")
      expect(extraction.raw_answer).to eq(JSON.parse(recorded_answer("anthropic_acme_screen", candidate: opportunity.id)).dig("content", 0, "text"))
    end

    it "prepares the Email first and gives the LLM its text and each candidate's fields" do
      opportunity = Opportunity.start!(stage: :screening, company: acme, role_title: "Staff Engineer")
      opportunity.interviews.create!(kind: :phone_screen, status: :proposed)
      email = plain_email
      stub_anthropic(anthropic_body(valid_main_answer))

      extraction = described_class.main(email)

      expect(email.reload.prepared_text).to include("Subject: Interview at Acme")
      expect(extraction.input).to include(email.prepared_text, "id #{opportunity.id}: stage screening",
                                          "company: Acme (acme.example)", "title: Staff Engineer",
                                          "phone_screen, proposed, no time yet", "open Deadlines: none",
                                          "Calendar invites: none")
      body = anthropic_request_body
      expect(body.to_json).to include("relevant is true only for mail about the owner's own candidacy")
      expect(body.dig("messages", 0, "content", 0, "text")).to eq(extraction.input)
    end

    it "tells the LLM when the shortlist is empty" do
      email = plain_email(from_address: "someone@unknown.example")
      stub_anthropic(anthropic_body(valid_main_answer))

      extraction = described_class.main(email)

      expect(extraction).to have_attributes(candidate_ids: [], answered?: true)
      expect(extraction.input).to include("Candidate Opportunities: none")
    end

    it "passes code's reading of a calendar invite" do
      raw = mail_with_calendar_part(ics).to_s
      email = Email.create!(email_attributes(raw_source: raw))
      stub_anthropic(anthropic_body(valid_main_answer))

      extraction = described_class.main(email)

      expect(extraction.input).to include("UID interview-1@acme.example, REQUEST, sequence 0",
                                          "starts: 2026-12-15T10:00:00-08:00 (America/Los_Angeles)",
                                          "duration: 45 minutes")
    end

    it "keeps an answer that breaks the schema, with why, and no answer to apply" do
      email = plain_email
      stub_anthropic(anthropic_body({ "relevant" => "yes", "opportunities" => [] }))

      extraction = described_class.main(email)

      expect(extraction).to have_attributes(answer: nil, answered?: false)
      expect(extraction.raw_answer).to include('"relevant":"yes"')
      expect(extraction.error).to be_present
    end

    it "refuses a match that wasn't a candidate, or an Interview that isn't open on it" do
      opportunity = Opportunity.start!(company: acme)
      done = opportunity.interviews.create!(kind: :technical, status: :done, starts_at: 1.day.ago)
      stub_anthropic(anthropic_body(valid_main_answer(match: "999999")))

      wrong_match = described_class.main(plain_email)

      stub_anthropic(anthropic_body(valid_main_answer(
        match: opportunity.id.to_s,
        "interviews" => [ { "id" => done.id.to_s, "kind" => "technical", "status" => "done", "starts_at" => nil,
                            "time_zone" => nil, "duration_minutes" => nil, "reschedule_needed" => false, "people" => [], "confidence" => "low" } ]
      )))
      wrong_interview = described_class.main(plain_email)

      expect(wrong_match.error).to include("matches 999999, which is not a candidate")
      expect(wrong_interview.error).to include("names Interview #{done.id}, which is not open on it")
    end

    it "gives each candidate's open Deadlines, and accepts one it was given as done" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)
      deadline = opportunity.follow_ups.create!(kind: :deadline, what: "Return the take-home", due_on: Date.new(2026, 12, 10),
                                                source: :by_hand)
      opportunity.follow_ups.create!(kind: :deadline, what: "Old form", due_on: Date.new(2026, 12, 1), source: :by_hand).done!
      opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil)
      completed = [ { "id" => deadline.id.to_s, "supporting_sentence" => "Got it.", "confidence" => "high" } ]
      stub_anthropic(anthropic_body(valid_main_answer(match: opportunity.id.to_s, "completed_follow_ups" => completed)))

      extraction = described_class.main(plain_email)

      expect(extraction.input).to include("  open Deadlines:\n  - id #{deadline.id}: Return the take-home, due 2026-12-10")
      expect(extraction.input).not_to include("Old form", "Send portfolio")
      expect(extraction).to be_answered
    end

    it "keeps a failed call with its error" do
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 401, body: "{}")

      extraction = described_class.main(plain_email)

      expect(extraction).to be_persisted
      expect(extraction).to have_attributes(answered?: false, raw_answer: nil, model: "claude-haiku-5-5")
      expect(extraction.error).to be_present
    end

    it "is only for incoming mail" do
      expect { described_class.main(plain_email(direction: :sent)) }.to raise_error(ArgumentError, /sent-mail call/)
    end
  end

  describe ".sent_mail" do
    let(:opportunity) { Opportunity.start!(stage: :interviewing, company: acme, role_title: "Staff Engineer") }
    let(:deadline) do
      opportunity.follow_ups.create!(kind: :deadline, what: "Send the take-home", due_on: Date.new(2026, 12, 10), source: :by_hand)
    end
    let(:deadlines) { [ deadline ] }

    it "tells the LLM it is the owner's own message and gives only that Opportunity's open Deadlines" do
      email = plain_email(direction: :sent, from_address: "owner@home.example", to_addresses: [ "jo@acme.example" ])
      answer = { "completed_follow_ups" => [ { "id" => deadline.id.to_s, "supporting_sentence" => "Attached is my take-home.", "confidence" => "high" } ] }
      stub_anthropic(anthropic_body(answer))

      extraction = described_class.sent_mail(email, opportunity:, deadlines:)

      expect(extraction).to have_attributes(kind: "sent_mail", opportunity:, candidate_ids: [ opportunity.id ],
                                            answer:, error: nil)
      expect(extraction.input).to include("Email the owner sent:", "Opportunity: Acme (Staff Engineer)",
                                          "- id #{deadline.id}: Send the take-home, due 2026-12-10")
      body = anthropic_request_body
      expect(body.dig("output_config", "format", "schema", "properties").keys).to eq([ "completed_follow_ups" ])
      expect(body.to_json).to include("You read one email the owner sent")
    end

    it "refuses a Deadline it wasn't given" do
      email = plain_email(direction: :sent)
      stub_anthropic(anthropic_body({ "completed_follow_ups" => [ { "id" => "7", "supporting_sentence" => "x", "confidence" => "low" } ] }))

      extraction = described_class.sent_mail(email, opportunity:, deadlines:)

      expect(extraction.error).to eq("completes Deadline 7, which was not given")
    end

    it "needs open Deadlines and a sent Email" do
      expect { described_class.sent_mail(plain_email(direction: :sent), opportunity:, deadlines: []) }.to raise_error(ArgumentError)
      expect { described_class.sent_mail(plain_email, opportunity:, deadlines:) }.to raise_error(ArgumentError, /incoming/)
    end
  end
end
