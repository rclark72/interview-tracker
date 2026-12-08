require "rails_helper"

RSpec.describe ExtractUnprocessedEmailsJob do
  include ActiveJob::TestHelper

  def waiting_email(**attributes)
    raw = file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")
    Email.create!(email_attributes(raw_source: raw, **attributes))
  end

  def extraction(email, **attributes)
    Extraction.create!(email:, kind: :main, provider: "anthropic", model: "claude-haiku-5-5",
                       prompt_version: Extraction::Prompt::VERSION, input: "x", **attributes)
  end

  it "queues every incoming Email that passed the prefilter and has no answer from the model and prompt in use" do
    llm_setting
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

    described_class.perform_now

    queued = enqueued_jobs.select { _1["job_class"] == "ExtractEmailJob" }.map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]) }
    expect(queued).to contain_exactly(waiting, old_prompt, other_model, failed_once)
  end

  it "queues the sent-mail call for the owner's sent mail related to an open Deadline" do
    llm_setting
    acme = Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!)
    opportunity = Opportunity.start!(stage: :interviewing, company: acme)
    opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: Date.new(2026, 12, 10), source: :by_hand)
    submission = waiting_email(direction: :sent, from_address: spec_inbox.address, to_addresses: [ "jo@acme.example" ])

    described_class.perform_now

    queued = enqueued_jobs.select { _1["job_class"] == "CheckSentMailJob" }
                          .map { |job| job["arguments"].map { GlobalID::Locator.locate(_1["_aj_globalid"]) } }
    expect(queued).to eq([ [ submission, opportunity ] ])
  end

  it "leaves Emails waiting while the model in use has no key" do
    waiting_email

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
  end
end

RSpec.describe ExtractEmailJob do
  before { llm_setting }

  let(:email) { Email.create!(email_attributes(raw_source: file_fixture("emails/plain.eml").read.gsub("\n", "\r\n"))) }
  let(:answer) { { "relevant" => false, "reason" => "A job alert.", "opportunities" => [] } }

  it "runs the call and hands the answer to the applier" do
    stub_anthropic(anthropic_body(answer))
    allow(ExtractionApplier).to receive(:call)

    described_class.perform_now(email)

    expect(email.extractions.sole).to have_attributes(answer:)
    expect(ExtractionApplier).to have_received(:call).with(email.extractions.sole)
  end

  it "runs the Follow-up rules after applying the answer" do
    stub_anthropic(anthropic_body(answer))
    allow(FollowUpSweep).to receive(:call)

    described_class.perform_now(email)

    expect(FollowUpSweep).to have_received(:call)
  end

  it "hands nothing on when the call fails" do
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 401, body: "{}")
    allow(ExtractionApplier).to receive(:call)

    described_class.perform_now(email)

    expect(email.extractions.sole.error).to be_present
    expect(ExtractionApplier).not_to have_received(:call)
  end

  it "skips an Email that already has an answer" do
    stub_anthropic(anthropic_body(answer))
    described_class.perform_now(email)

    described_class.perform_now(email)

    expect(email.extractions.count).to eq(1)
  end
end

RSpec.describe CheckSentMailJob do
  before { llm_setting }

  let(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }
  let(:opportunity) { Opportunity.start!(stage: :interviewing, company: acme) }
  let!(:deadline) do
    opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: Date.new(2026, 12, 10), source: :by_hand)
  end
  let(:submission) do
    Email.create!(email_attributes(direction: :sent, from_address: spec_inbox.address, to_addresses: [ "jo@acme.example" ],
                                   raw_source: "From: owner@home.example\r\n\r\nAttached is my take-home."))
  end
  let(:completed) { { "completed_follow_ups" => [ { "id" => deadline.id.to_s, "supporting_sentence" => "Attached.", "confidence" => "high" } ] } }

  it "closes the Deadline the sent-mail call reports done" do
    stub_anthropic(anthropic_body(completed))

    described_class.perform_now(submission, opportunity)

    expect(deadline.reload).to have_attributes(state: "done", closed_by_email: submission)
  end

  it "skips a pair that is no longer waiting" do
    stub_anthropic(anthropic_body(completed))
    described_class.perform_now(submission, opportunity)

    described_class.perform_now(submission, opportunity)

    expect(Extraction.count).to eq(1)
  end
end
