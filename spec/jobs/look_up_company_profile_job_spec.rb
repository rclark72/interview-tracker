require "rails_helper"

RSpec.describe LookUpCompanyProfileJob do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }

  it "says no LLM key is saved instead of retrying" do
    described_class.perform_now(company)

    expect(company.profile.reload).to have_attributes(status: "failed")
    expect(company.profile.failure_reason).to include("No LLM key is saved yet")
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end

  it "tries a failed call again later" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 500, body: "{}")

    expect { described_class.perform_now(company) }.to have_enqueued_job(described_class).with(company)
    expect(company.profile.reload).to be_looking_up
  end

  it "stops at once when the key is refused or has no credits, marking the key and the profile as failed because of it" do
    company
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_no_credits)

    described_class.perform_now(company)

    expect(company.profile.reload).to have_attributes(status: "failed", key_failure: "no_credits")
    expect(CompanyProfile.failed_because_of_key).to eq([ company.profile ])
    expect(LlmKey.in_use).to have_attributes(failing?: true, failure: :no_credits)
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end

  it "doesn't blame a new key saved while the lookup made with the old one was being refused" do
    company
    llm_setting(key: "old-key")
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do
      Setting.current.update!(anthropic_api_key: "new-key")
      anthropic_no_credits
    end

    described_class.perform_now(company)

    expect(LlmKey.in_use).to have_attributes(failing?: false, can_search: :unknown)
  end

  it "doesn't blame the key for a failure it tries again" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 500, body: "{}")

    perform_enqueued_jobs { described_class.perform_later(company) }

    expect(company.profile.reload).to have_attributes(status: "failed", key_failure: nil)
    expect(CompanyProfile.failed_because_of_key).to be_empty
    expect(LlmKey.in_use).not_to be_failing
  end

  it "makes no call while the key in use is failing, leaving the lookup for the catch-up, with no Flag" do
    company
    LlmKey.new(llm_setting, "anthropic").failing!(:wrong_key)

    described_class.perform_now(company)

    expect(WebMock).not_to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
    expect(CompanyProfile.failed_because_of_key).to eq([ company.profile ])
    expect(company.flags).to be_empty
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end
end
