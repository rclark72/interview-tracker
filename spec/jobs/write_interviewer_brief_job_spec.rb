require "rails_helper"

# Contact profiles spec, section 7: while the LLM key is failing, briefs wait ("LLM key failing")
# and catch up through LlmKeyCatchUpJob; never written in the Demo (section 11).
RSpec.describe WriteInterviewerBriefJob do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:interview) { Interview.create!(opportunity: Opportunity.start!(stage: "interviewing", company:), kind: :technical, status: :proposed, contacts: [ contact ]) }
  let(:profile) do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            name: "Avery Blake", raw: { "headline" => "Head of Dispatch" }, web_findings: [], web_findings_status: :found)
  end
  let(:brief) { InterviewerBrief.create!(interview:, contact_profile: profile, status: :writing) }

  it "writes the brief" do
    llm_setting
    stub_anthropic(recorded_answer("anthropic_avery_blake_brief_without_owner_profile"))

    described_class.perform_now(brief)

    expect(brief.reload).to be_written
  end

  it "waits for the key with no call while it is failing, keeping what it said before" do
    LlmKey.in_use(llm_setting).failing!(:no_credits)
    brief.update!(content: { "who_they_are" => [ "An earlier line." ] })

    described_class.perform_now(brief)

    expect(brief.reload).to have_attributes(status: "waiting_for_key", who_they_are: [ "An earlier line." ])
    expect(WebMock).not_to have_requested(:any, //)
  end

  it "waits for the key when the call is refused because of it, and marks the key failing" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_wrong_key)

    described_class.perform_now(brief)

    expect(brief.reload).to be_waiting_for_key
    expect(LlmKey.in_use).to be_failing
  end

  it "is tried again on another failure, and says it failed after the last try" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_error(500, "api_error", "Internal server error"))

    perform_enqueued_jobs { described_class.perform_later(brief) }

    expect(brief.reload).to be_failed
  end

  it "finishes quietly when Not them deleted the profile while it wrote" do
    llm_setting
    brief
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do
      profile.not_them!
      llm_answer("anthropic", recorded_answer("anthropic_avery_blake_brief_without_owner_profile"))
    end

    perform_enqueued_jobs { described_class.perform_later(brief) }

    expect(InterviewerBrief.count).to eq(0)
  end

  it "never calls the LLM in the Demo, and a brief queued before it started stops writing" do
    llm_setting
    described_class.perform_later(brief)
    Setting.current.update!(demo_loaded: true)

    perform_enqueued_jobs(only: described_class)

    expect(WebMock).not_to have_requested(:any, //)
    expect(brief.reload.status).to be_nil
  end
end
