require "rails_helper"

# Issue #120's done-when (onboarding spec, section 7): credits revoked mid-run show the banner and
# pause extraction, and fixing the key catches up with no other owner action.
RSpec.describe "Catching up once the LLM key passes again", type: :request do
  include ActiveJob::TestHelper

  def answer(body) = { status: 200, headers: { "Content-Type" => "application/json" }, body: anthropic_body(body) }

  # Extraction and the key test's first call make no web search; lookups and its second call do.
  def stub_calls(plain, search)
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).with { !web_search_request?("anthropic", _1) }.to_return(*plain)
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).with { web_search_request?("anthropic", _1) }.to_return(*search)
  end

  it "pauses when the credits run out mid-run, then extracts and looks up what waited once a topped-up key is saved" do
    llm_setting
    not_a_job = answer({ "relevant" => false, "reason" => "A newsletter.", "opportunities" => [] })
    stub_calls([ not_a_job, anthropic_no_credits ], [ anthropic_no_credits ])
    raw_source = file_fixture("emails/plain.eml").read.gsub("\n", "\r\n")
    emails = 3.times.map { Email.create!(email_attributes(raw_source:)) }

    company = perform_enqueued_jobs do
      ExtractUnprocessedEmailsJob.perform_later
      Company.create!(name: "Northwind Freight")
    end

    expect(emails.map { _1.reload.processing_state }).to eq(%w[checked unprocessed unprocessed])
    expect(company.profile.reload).to have_attributes(status: "failed", key_failure: "no_credits")
    # Two extraction calls; the lookup, made after the key failed, waits for it with no call.
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL).twice
    get root_path
    expect(response.body).to include("Reading mail is paused")

    stub_calls([ not_a_job ], [ answer({ "found" => false }) ])
    perform_enqueued_jobs do
      patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-topped-up" } }
    end

    expect(emails.map { _1.reload.processing_state }).to all(eq("checked"))
    expect(company.profile.reload).to have_attributes(status: "not_found", key_failure: nil)
    expect(Setting.current).to have_attributes(llm_key_failing?: false, llm_key_can_search: :yes)
    get root_path
    expect(response.body).not_to include("Reading mail is paused")
  end

  describe "when a key is saved" do
    def catch_ups = enqueued_jobs.count { _1["job_class"] == "LlmKeyCatchUpJob" }

    before { llm_setting.llm_key_failing!("anthropic", :no_credits) }

    it "waits for the new key's test, and catches up on nothing when it finds no credits" do
      stub_calls([ anthropic_no_credits ], [ anthropic_no_credits ])

      patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-still-empty" } }

      expect(Setting.current).to be_llm_key_failing
      expect(catch_ups).to eq(0)
    end

    it "catches up once when the new key's test passes, searching included" do
      stub_calls([ answer({ ok: true }) ], [ answer({ ok: true }) ])

      patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-topped-up" } }

      expect(Setting.current).to have_attributes(llm_key_failing?: false, llm_key_can_search: :yes)
      expect(catch_ups).to eq(1)
    end
  end
end
