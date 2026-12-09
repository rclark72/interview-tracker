require "rails_helper"

# Contact profiles spec, section 6: web findings wait for the LLM key while it can't make the call,
# say nothing when it can't search, and never run in the Demo (section 11). Each lookup starts by
# clearing what an earlier one found ("replaced on Look up again"), so one that ends without
# findings never leaves old ones.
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

  it "waits for the key with no call while it is failing, with what was found before cleared" do
    LlmKey.in_use(llm_setting).failing!(:no_credits)
    profile.update!(web_findings: earlier, web_findings_status: :found)

    perform_enqueued_jobs { profile.look_up_web_findings_later }

    expect(profile.reload).to have_attributes(web_findings_status: "waiting_for_key", web_findings: nil)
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

  it "skips, with no call and no failure, while the key in use is known not to search, leaving no findings" do
    llm_setting.update!(anthropic_key_can_search: "no")
    profile.update!(web_findings: earlier, web_findings_status: :found)

    perform_enqueued_jobs { profile.look_up_web_findings_later }

    expect(profile.reload).to have_attributes(web_findings_status: "skipped", web_findings: nil)
    expect(WebMock).not_to have_requested(:any, //)
  end

  it "is tried again on another failure, and says it failed after the last try, with what was found before cleared" do
    llm_setting
    profile.update!(web_findings: earlier, web_findings_status: :found)
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(anthropic_error(500, "api_error", "Internal server error"))

    perform_enqueued_jobs { profile.look_up_web_findings_later }

    expect(profile.reload).to have_attributes(web_findings_status: "failed", web_findings: nil)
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

  it "never calls the LLM in the Demo, and a lookup queued before it started stops looking up" do
    llm_setting
    profile.look_up_web_findings_later
    Setting.current.update!(demo_loaded: true)

    perform_enqueued_jobs(only: described_class)

    expect(WebMock).not_to have_requested(:any, //)
    expect(profile.reload).to have_attributes(web_findings: nil, web_findings_status: nil)
  end
end
