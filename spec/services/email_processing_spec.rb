require "rails_helper"

RSpec.describe EmailProcessing do
  include ActiveSupport::Testing::TimeHelpers

  subject(:processing) { described_class.new }

  def waiting_email(**attributes)
    raw = file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")
    Email.create!(email_attributes(raw_source: raw, **attributes))
  end

  def extraction(email, **attributes)
    Extraction.create!(email:, kind: :main, provider: "anthropic", model: "claude-haiku-5-5",
                       prompt_version: Extraction::Prompt::VERSION, input: "x", **attributes)
  end

  let(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }
  let(:lookalike) { { "relevant" => false, "reason" => "A job alert.", "opportunities" => [] } }

  before { llm_setting }

  describe "#waiting" do
    it "holds incoming Emails that passed the prefilter and have no answer from the model and prompt in use" do
      waiting = waiting_email
      old_prompt = waiting_email.tap { extraction(_1, answer: {}, prompt_version: Extraction::Prompt::VERSION - 1) }
      other_model = waiting_email.tap { extraction(_1, answer: {}, model: "gpt-6-luna") }
      failed_once = waiting_email.tap { extraction(_1, error: "timeout") }
      waiting_email.tap { extraction(_1, answer: {}) }
      3.times.reduce(waiting_email) { |email, _| email.tap { extraction(_1, error: "bad answer") } }
      waiting_email(direction: :sent)
      Email.create!(email_attributes(processing_state: :filtered, prefilter_rule: "bulk_sender"))
      waiting_email(processing_state: :checked, relevant: false)
      Email.create!(email_attributes)

      expect(processing.waiting).to contain_exactly(waiting, old_prompt, other_model, failed_once)
    end

    it "keeps holding an Email whose calls failed because of the key, however many did" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)
      opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: Date.new(2026, 12, 10), source: :by_hand)
      incoming = waiting_email
      submission = waiting_email(direction: :sent, from_address: spec_inbox.address, to_addresses: [ "jo@acme.example" ])
      4.times do
        extraction(incoming, error: "401", key_failure: "wrong_key")
        extraction(submission, kind: :sent_mail, opportunity:, error: "402", key_failure: "no_credits")
      end

      expect(processing.waiting).to contain_exactly(incoming, submission)
    end

    it "holds the owner's sent mail related to an open Deadline, oldest first" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)
      opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: Date.new(2026, 12, 10), source: :by_hand)
      opportunity.follow_ups.deadline.sole.update!(created_at: 3.hours.ago)
      incoming = waiting_email(sent_at: 1.hour.ago)
      submission = waiting_email(direction: :sent, from_address: spec_inbox.address, to_addresses: [ "jo@acme.example" ],
                                 sent_at: 2.hours.ago)

      expect(processing.waiting).to eq([ submission, incoming ])
    end
  end

  describe "#process" do
    it "makes the main call for an incoming Email and applies its answer" do
      stub_anthropic(anthropic_body(lookalike))
      email = waiting_email

      processed = processing.process(email)

      expect(processed.extractions).to eq([ email.extractions.sole ])
      expect(email.reload).to have_attributes(processing_state: "checked", relevant: false)
    end

    it "folds duplicate Interviews on the Opportunities the answer landed on" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)
      at = Time.utc(2026, 11, 20, 18)
      opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: at, calendar_uid: "a", calendar_sequence: 0)
      opportunity.interviews.create!(kind: :other, status: :scheduled, starts_at: at)
      email = waiting_email
      allow(ExtractionApplier).to receive(:call).and_return([ opportunity ])
      stub_anthropic(anthropic_body(lookalike))

      processing.process(email)

      expect(opportunity.interviews.reload.map(&:calendar_uid)).to eq([ "a" ])
    end

    it "applies nothing when the call fails" do
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 401, body: "{}")
      email = waiting_email

      processed = processing.process(email)

      expect(email.extractions.sole.error).to be_present
      expect(processed.landed).to be_empty
      expect(email.reload.processing_state).to eq("unprocessed")
    end

    it "marks the key failing when a call fails because of it, and keeps the Email waiting" do
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_wrong_key)
      email = waiting_email

      EmailProcessing::MAX_FAILURES.times { processing.process(email) }

      expect(Setting.current).to have_attributes(llm_key_failing?: true, llm_key_failure: :wrong_key)
      expect(email.extractions.map(&:key_failure)).to all(eq("wrong_key"))
      expect(processing.waiting).to eq([ email ])
    end

    it "doesn't blame a new key saved while a call made with the old one was being refused" do
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do
        Setting.current.update!(anthropic_api_key: "sk-ant-new")
        anthropic_wrong_key
      end

      processing.process(waiting_email)

      expect(Setting.current).not_to be_llm_key_failing
    end

    it "doesn't blame the key when the provider fails for another reason" do
      # https://platform.claude.com/docs/en/api/errors: 400 invalid_request_error, not the key's fault.
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_error(400, "invalid_request_error", "bad request"))
      email = waiting_email

      processing.process(email)

      expect(Setting.current).not_to be_llm_key_failing
      expect(email.extractions.sole).to have_attributes(key_failure: nil, error: be_present)
    end

    it "leaves an Email that is not waiting alone" do
      stub_anthropic(anthropic_body(lookalike))
      email = waiting_email
      processing.process(email)

      expect(processing.process(email).extractions).to be_empty
      expect(email.extractions.count).to eq(1)
    end

    it "runs the Follow-up rules after applying, so a Reply owed meets a reply already sent" do
      opportunity = Opportunity.start!(stage: :screening, company: acme)
      ask = waiting_email(sent_at: 2.days.ago, thread_key: "t1")
      opportunity.emails << ask
      opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times", due_on: Date.current, source: :email, email: ask)
      waiting_email(direction: :sent, from_address: spec_inbox.address, to_addresses: [ "jo@acme.example" ],
                    sent_at: 1.day.ago, thread_key: "t1", in_reply_to: ask.message_id)
      stub_anthropic(anthropic_body(lookalike))

      processing.process(waiting_email)

      expect(opportunity.follow_ups.sole).to have_attributes(state: "done", closed_reason: "reply_sent")
    end

    it "makes the sent-mail call for the owner's sent message and closes the Deadline it reports done" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)
      deadline = opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: Date.new(2026, 12, 10),
                                                source: :by_hand)
      submission = Email.create!(email_attributes(direction: :sent, from_address: spec_inbox.address,
                                                  to_addresses: [ "jo@acme.example" ],
                                                  raw_source: "From: owner@home.example\r\n\r\nAttached is my take-home."))
      stub_anthropic(anthropic_body({ "completed_follow_ups" => [
        { "id" => deadline.id.to_s, "supporting_sentence" => "Attached.", "confidence" => "high" }
      ] }))

      processing.process(submission)
      processing.process(submission)

      expect(deadline.reload).to have_attributes(state: "done", closed_by_email: submission)
      expect(Extraction.sent_mail.count).to eq(1)
    end
  end

  describe "#tick" do
    let(:start) { Time.utc(2026, 9, 1, 12) }

    before { spec_inbox.update!(backfilled_at: start - 1.day) }

    def applied_opportunity
      first = Email.create!(email_attributes(sent_at: start, to_addresses: [ spec_inbox.address ]))
      Opportunity.start!(stage: :applied, cause: :email, email: first, at: start).tap { _1.emails << first }
    end

    it "moves an Opportunity whose Quiet period ran out to Ghosted" do
      opportunity = applied_opportunity

      travel_to(start + 31.days) { processing.tick }

      expect(opportunity.reload.stage).to eq("ghosted")
    end

    it "looks only up to the oldest incoming Email still waiting, which may restart the clock" do
      opportunity = applied_opportunity
      waiting_email(sent_at: start + 29.days)

      travel_to(start + 31.days) { processing.tick }

      expect(opportunity.reload.stage).to eq("applied")
    end

    it "runs the Follow-up rules" do
      opportunity = applied_opportunity
      interview = opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: start + 3.days)

      travel_to(start + 1.day) { processing.tick }

      expect(opportunity.follow_ups.sole).to have_attributes(kind: "prep", interview:)
    end

    it "marks a scheduled Interview done once it has ended, only up to the oldest Email still waiting" do
      opportunity = applied_opportunity
      held = opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: start + 1.day,
                                            duration_minutes: 30)
      later = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: start + 5.days)
      waiting_email(sent_at: start + 3.days)

      travel_to(start + 10.days) { processing.tick }

      expect(held.reload.status).to eq("done")
      expect(later.reload.status).to eq("scheduled")
    end
  end
end
