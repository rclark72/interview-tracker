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
