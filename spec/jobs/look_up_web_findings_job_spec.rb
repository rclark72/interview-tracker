require "rails_helper"

# Contact profiles spec, section 6: web findings wait for the LLM key while it can't make the call,
# say nothing when it can't search, and never run in the Demo (section 11).
RSpec.describe LookUpWebFindingsJob do
  include ActiveJob::TestHelper

  let(:contact) { Contact.create!(name: "Avery Blake", employer: Company.create!(name: "Northwind Freight")) }
  let(:profile) do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            name: "Avery Blake", current_company_name: "Northwind Freight", web_findings_status: :looking_up)
  end
  let(:earlier) { [ { "text" => "An earlier talk.", "url" => "https://old.example.com/talk" } ] }

  it "keeps what the stronger model found" do
    llm_setting
    stub_anthropic(recorded_answer("anthropic_avery_blake_web_findings"))

    described_class.perform_now(profile)

    expect(profile.reload).to be_web_findings_found
    expect(profile.web_findings.size).to eq(2)
  end

  it "waits for the key with no call while it is failing, keeping what was found before" do
    LlmKey.in_use(llm_setting).failing!(:no_credits)
    profile.update!(web_findings: earlier)

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(web_findings_status: "waiting_for_key", web_findings: earlier)
    expect(WebMock).not_to have_requested(:any, //)
  end

  it "waits for a key with no call while none is saved" do
    described_class.perform_now(profile)

    expect(profile.reload).to be_web_findings_waiting_for_key
    expect(WebMock).not_to have_requested(:any, //)
  end

  it "waits for the key when the call is refused because of it, and marks the key failing" do
    llm_setting
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_wrong_key)

    described_class.perform_now(profile)

    expect(profile.reload).to be_web_findings_waiting_for_key
    expect(LlmKey.in_use).to be_failing
  end

  it "skips, with no call and no failure, while the key in use is known not to search" do
    llm_setting.update!(anthropic_key_can_search: "no")
    profile.update!(web_findings: earlier)

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(web_findings_status: "skipped", web_findings: earlier)
    expect(WebMock).not_to have_requested(:any, //)
  end

  it "is tried again on another failure, and says it failed after the last try, keeping what was found before" do
    llm_setting
    profile.update!(web_findings: earlier)
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_error(500, "api_error", "Internal server error"))

    perform_enqueued_jobs { described_class.perform_later(profile) }

    expect(profile.reload).to have_attributes(web_findings_status: "failed", web_findings: earlier)
  end

  it "finishes quietly when Not them deleted the profile while it searched" do
    llm_setting
    profile
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do
      profile.not_them!
      llm_answer("anthropic", recorded_answer("anthropic_avery_blake_web_findings"))
    end

    perform_enqueued_jobs { described_class.perform_later(profile) }

    expect(ContactProfile.where(contact:)).to be_empty
  end

  it "never calls the LLM in the Demo" do
    llm_setting.update!(demo_loaded: true)

    described_class.perform_now(profile)

    expect(WebMock).not_to have_requested(:any, //)
    expect(profile.reload.web_findings).to be_nil
  end
end
