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
    expect(Setting.current).to have_attributes(llm_key_failing?: true, llm_key_failure: :no_credits)
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end

  it "doesn't blame a new key saved while the lookup made with the old one was being refused" do
    company
    key_test_setting("gemini")
    refusals = [
      anthropic_no_credits,
      # https://ai.google.dev/gemini-api/docs/api-errors: 400 failed_precondition, billing isn't
      # enabled on the project.
      { status: 400, headers: { "Content-Type" => "application/json" },
        body: { error: { code: 400, message: "Search grounding requires billing.", status: "FAILED_PRECONDITION" } }.to_json }
    ]
    [ [ "claude-haiku-5-5", LlmSpecHelpers::ANTHROPIC_URL, refusals.first ], [ "gemini-3.5-flash-lite", LlmSpecHelpers::GEMINI_URL, refusals.last ] ]
      .each do |model, url, refusal|
        provider = Setting::LLM_MODELS.dig(model, :provider)
        Setting.current.update!(llm_model: model, Setting::KEY_COLUMNS.fetch(provider) => "old-key")
        stub_request(:post, url).to_return do
          Setting.current.update!(Setting::KEY_COLUMNS.fetch(provider) => "new-key")
          refusal
        end

        described_class.perform_now(company)

        expect(Setting.current).to have_attributes(llm_key_failing?: false, llm_key_can_search: :unknown)
      end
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
    expect(Setting.current.llm_key_can_search).to eq(:no)
    expect(Setting.current).not_to be_llm_key_failing
    expect(company.flags).to be_empty
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(0)
  end

  it "makes no call while the key in use is failing, leaving the lookup for the catch-up, with no Flag" do
    company
    llm_setting.llm_key_failing!("anthropic", :wrong_key)

    described_class.perform_now(company)

    expect(WebMock).not_to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
    expect(CompanyProfile.failed_because_of_key).to eq([ company.profile ])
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
