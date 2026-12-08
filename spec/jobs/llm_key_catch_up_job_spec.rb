require "rails_helper"

RSpec.describe LlmKeyCatchUpJob do
  include ActiveJob::TestHelper

  def test_result(outcome) = LlmKeyTest::Result.new(provider: "anthropic", outcome:)

  def queued(job_class) = enqueued_jobs.select { _1["job_class"] == job_class.name }

  def looked_up = queued(LookUpCompanyProfileJob).map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]) }

  # A Company whose profile ended as status, made before any key was saved so nothing is queued.
  def company_with_profile(name, status, **attributes)
    Company.create!(name:).tap { _1.create_profile!(status:, **attributes) }
  end

  it "extracts the Emails that waited and retries the lookups that failed because of the key, and nothing else" do
    refused = company_with_profile("Refused", :failed, key_failure: "no_credits", failure_reason: "The lookup was refused")
    company_with_profile("Unknown", :not_found, failure_reason: "Nothing reliable was found about Unknown.")
    company_with_profile("Flaky", :failed, failure_reason: "The lookup failed 3 times.")
    Company.create!(name: "No profile")
    llm_setting

    described_class.perform_now

    expect(queued(ExtractUnprocessedEmailsJob).size).to eq(1)
    expect(looked_up).to contain_exactly(refused)
    expect(refused.profile.reload).to be_looking_up
    expect(CompanyProfile.not_found.count).to eq(1)
  end

  it "looks up every Company without a profile once the key in use can search, the skipped ones too" do
    refused = company_with_profile("Refused", :failed, key_failure: "wrong_key")
    skipped = company_with_profile("Skipped", :skipped, failure_reason: "Company profile needs billing on your Gemini key.")
    company_with_profile("Unknown", :not_found)
    company_with_profile("Found", :found, summary: "Ships freight.")
    missing = Company.create!(name: "No profile")
    LlmKey.in_use(llm_setting).tested!(test_result(:works))
    clear_enqueued_jobs

    described_class.perform_now

    expect(looked_up).to contain_exactly(refused, skipped, missing)
    expect(missing.reload.profile).to be_looking_up
  end

  it "does nothing when the key in use is failing again by the time it runs, as when a new key's test finds no credits" do
    company_with_profile("Refused", :failed, key_failure: "no_credits")
    Company.create!(name: "No profile")
    LlmKey.in_use(llm_setting).tested!(test_result(:works))
    LlmKey.new(Setting.current, "anthropic").failing!(:no_credits)
    clear_enqueued_jobs

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
  end
end
