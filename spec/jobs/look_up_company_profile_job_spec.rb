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
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(
      status: 402, headers: { "Content-Type" => "application/json" },
      body: { type: "error", error: { type: "billing_error", message: "Your credit balance is too low" } }.to_json
    )

    described_class.perform_now(company)

    expect(company.profile.reload).to have_attributes(status: "failed", key_failure: "no_credits")
    expect(CompanyProfile.failed_because_of_key).to eq([ company.profile ])
    expect(Setting.current).to have_attributes(llm_key_failing?: true, llm_key_failure: :no_credits)
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end

  it "doesn't blame the key for a failure it tries again" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 500, body: "{}")

    perform_enqueued_jobs { described_class.perform_later(company) }

    expect(company.profile.reload).to have_attributes(status: "failed", key_failure: nil)
    expect(CompanyProfile.failed_because_of_key).to be_empty
    expect(Setting.current).not_to be_llm_key_failing
  end
  it "skips the lookup without trying again when the Gemini key is refused search for want of billing" do
    company
    key_test_setting("gemini")
    # https://ai.google.dev/gemini-api/docs/api-errors: 400 failed_precondition, the free tier
    # isn't available in the region or billing isn't enabled on the project.
    stub_key_test_call("gemini", { status: 400, error: { status: "FAILED_PRECONDITION",
                                                         message: "Search grounding requires billing." } }, search: true)

    described_class.perform_now(company)

    expect(company.profile.reload).to be_skipped
    expect(company.profile.failure_reason).to eq("Company profile needs billing on your Gemini key.")
    expect(Setting.current.llm_key_can_search).to eq(:no)
    expect(Setting.current).not_to be_llm_key_failing
    expect(company.flags).to be_empty
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end
  it "makes no call for a lookup queued before the key in use was known not to search" do
    company
    key_test_setting("gemini").llm_key_cant_search!("gemini")

    described_class.perform_now(company)

    expect(company.profile.reload).to be_skipped
    expect(WebMock).not_to have_requested(:post, LlmSpecHelpers::GEMINI_URL)
  end
end
