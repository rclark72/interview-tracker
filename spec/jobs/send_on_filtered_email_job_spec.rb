require "rails_helper"

RSpec.describe SendOnFilteredEmailJob do
  include ActiveJob::TestHelper

  let(:email) { Email.create!(email_attributes(processing_state: :filtered, prefilter_rule: "no_match")) }

  def sources(&fetch) = Struct.new(:fetch).new.tap { |s| s.define_singleton_method(:fetch, &fetch) }

  it "fetches the body, marks it passed by hand and queues extraction" do
    llm_setting
    fetched = sources { |emails| emails.each { _1.update!(raw_source: "Hi") } }

    described_class.perform_now(email, sources: fetched)

    expect(email.reload).to have_attributes(processing_state: "unprocessed", prefilter_rule: "by_hand", raw_source: "Hi")
    expect(enqueued_jobs.map { _1["job_class"] }).to eq([ "ExtractEmailJob" ])
  end

  it "leaves it waiting, unqueued, while the model in use has no key" do
    described_class.perform_now(email, sources: sources { |emails| emails.each { _1.update!(raw_source: "Hi") } })

    expect(email.reload).to be_unprocessed
    expect(enqueued_jobs).to be_empty
  end

  it "leaves it waiting, unqueued, while the key in use is failing" do
    LlmKey.new(llm_setting, "anthropic").failing!(:wrong_key)

    described_class.perform_now(email, sources: sources { |emails| emails.each { _1.update!(raw_source: "Hi") } })

    expect(email.reload).to be_unprocessed
    expect(enqueued_jobs).to be_empty
  end

  it "keeps it filtered, with its rule, when the message is gone from the server" do
    described_class.perform_now(email, sources: sources { |_emails| [] })

    expect(email.reload).to have_attributes(processing_state: "filtered", prefilter_rule: "no_match")
  end

  it "keeps it filtered when the server can't be reached, and raises for a retry" do
    expect { described_class.perform_now(email, sources: sources { |_emails| raise IOError, "reset" }) }.to raise_error(IOError)

    expect(email.reload).to have_attributes(processing_state: "filtered", prefilter_rule: "no_match")
  end

  it "does nothing for an Email already sent on" do
    email.update!(processing_state: :unprocessed, prefilter_rule: "by_hand")

    described_class.perform_now(email, sources: sources { |_emails| raise "should not fetch" })

    expect(enqueued_jobs).to be_empty
  end

  it "fetches nothing and sends nothing on while the Demo runs" do
    llm_setting.update!(demo_loaded: true)
    allow(Imap::Session).to receive(:open)

    described_class.perform_now(email)

    expect(Imap::Session).not_to have_received(:open)
    expect(email.reload).to have_attributes(processing_state: "filtered", prefilter_rule: "no_match")
    expect(enqueued_jobs).to be_empty
  end
end
