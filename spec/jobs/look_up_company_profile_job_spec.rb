require "rails_helper"

RSpec.describe LookUpCompanyProfileJob do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }

  it "says no LLM key is saved instead of retrying" do
    described_class.perform_now(company)

    expect(company.profile.reload).to have_attributes(status: "failed")
    expect(company.profile.failure_reason).to include("No LLM key is saved yet")
    expect(enqueued_jobs.count { _1["job_class"] == described_class.name }).to eq(1) # only the one from create
  end

  it "tries a failed call again later" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 500, body: "{}")

    expect { described_class.perform_now(company) }.to have_enqueued_job(described_class).with(company)
    expect(company.profile.reload).to be_looking_up
  end
end
