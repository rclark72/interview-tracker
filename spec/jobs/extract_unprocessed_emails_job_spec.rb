require "rails_helper"

RSpec.describe ExtractUnprocessedEmailsJob do
  include ActiveJob::TestHelper

  def waiting_email(**attributes)
    Email.create!(email_attributes(raw_source: file_fixture("emails/plain.eml").read.gsub("\n", "\r\n"), **attributes))
  end

  def queued = enqueued_jobs.select { _1["job_class"] == "ExtractEmailJob" }.map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]) }

  it "queues every Email that waits, incoming or sent" do
    llm_setting
    acme = Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!)
    opportunity = Opportunity.start!(stage: :interviewing, company: acme)
    opportunity.follow_ups.create!(kind: :deadline, what: "Take-home", due_on: Date.new(2026, 12, 10), source: :by_hand)
    incoming = waiting_email
    submission = waiting_email(direction: :sent, from_address: spec_inbox.address, to_addresses: [ "jo@acme.example" ])

    described_class.perform_now

    expect(queued).to contain_exactly(incoming, submission)
  end

  it "leaves Emails waiting while the model in use has no key" do
    waiting_email

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
  end

  it "leaves Emails waiting while the key in use is failing, until a key is saved" do
    setting = llm_setting
    LlmKey.new(setting, "anthropic").failing!(:no_credits)
    email = waiting_email

    described_class.perform_now
    expect(enqueued_jobs).to be_empty

    setting.update!(anthropic_api_key: "sk-ant-topped-up")
    described_class.perform_now
    expect(queued).to contain_exactly(email)
  end

  it "leaves Emails waiting while the Demo runs, even with a key saved" do
    llm_setting.update!(demo_loaded: true)
    waiting_email

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
  end
end

RSpec.describe ExtractEmailJob do
  it "processes the Email" do
    llm_setting
    stub_anthropic(anthropic_body({ "relevant" => false, "reason" => "A job alert.", "opportunities" => [] }))
    email = Email.create!(email_attributes(raw_source: file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")))

    described_class.perform_now(email)

    expect(email.reload).to have_attributes(processing_state: "checked", relevant: false)
  end

  it "pauses once the key runs out of credits: Emails already queued make no LLM call and stay unprocessed" do
    llm_setting
    refusal = stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_no_credits)
    raw_source = file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")
    first, second = 2.times.map { Email.create!(email_attributes(raw_source:)) }

    described_class.perform_now(first)
    described_class.perform_now(second)

    expect(refusal).to have_been_requested.once
    expect([ first.reload, second.reload ]).to all(be_unprocessed)
    expect(EmailProcessing.new.waiting).to include(first, second)
  end

  it "makes no LLM call while no key is saved for the model in use, leaving the Email waiting" do
    email = Email.create!(email_attributes(raw_source: file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")))

    described_class.perform_now(email)

    expect(a_request(:any, //)).not_to have_been_made
    expect(email.reload).to be_unprocessed
  end

  it "makes no LLM call while the Demo runs, even with a key saved" do
    llm_setting.update!(demo_loaded: true)
    email = Email.create!(email_attributes(raw_source: file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")))

    described_class.perform_now(email)

    expect(a_request(:any, //)).not_to have_been_made
    expect(email.reload).to be_unprocessed
  end
end

RSpec.describe ExtractEmailJob, "queue" do
  it "runs on the extraction queue, which Sidekiq works one Email at a time" do
    expect(described_class.new.queue_name).to eq("extraction")
  end
end
