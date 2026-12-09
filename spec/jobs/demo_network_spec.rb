require "rails_helper"

# Nothing leaves the machine in the Demo (onboarding spec, sections 8 and 9): every scheduled job
# makes no request with no keys saved, and once an LLM key is, only Company profile lookups reach
# it, never a Contact's web findings (contact profiles spec, section 11). Brandfetch logos, which
# the browser fetches, are spec/requests/demo_mode_spec.rb's.
RSpec.describe "The Demo's network use" do
  include ActiveJob::TestHelper

  before do
    stub_request(:any, //).to_return(status: 503)
    # Jobs queued while it loads run too.
    perform_enqueued_jobs { expect(Demo.start!(time_zone: "America/Chicago")).to be(true) }
  end

  def requests = WebMock::RequestRegistry.instance.requested_signatures.hash.keys

  # The poll the schedule runs every 15 minutes, the lookups at Sidekiq's startup, the catch-up a
  # passing key test queues, and everything they queue.
  def run_every_scheduled_job
    perform_enqueued_jobs do
      SyncInboxesJob.perform_later
      ExtractUnprocessedEmailsJob.perform_later
      CompanyProfile.look_up_missing_later
      LlmKeyCatchUpJob.perform_later
    end
  end

  it "makes no request with no keys saved" do
    run_every_scheduled_job

    expect(requests).to be_empty
    expect(CompanyProfile.count).to eq(0)
  end

  it "makes only Company profile lookups once an LLM key is saved, and extracts nothing or looks anyone up on the web" do
    contact = Contact.joins(:interviews).first
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            web_findings_status: :waiting_for_key)
    Setting.current.update!(anthropic_api_key: "sk-ant-spec")
    Setting.current.update!(anthropic_key_can_search: "yes")

    run_every_scheduled_job

    expect(requests).to be_present
    expect(requests.map { _1.uri.host }.uniq).to eq([ "api.anthropic.com" ])
    expect(requests.map { JSON.parse(_1.body)["tools"].to_a.map { |tool| tool["name"] } }).to all(include("web_search"))
    expect(requests.map { JSON.parse(_1.body)["model"] }.uniq).to eq([ Setting.current.llm_model ])
    expect(contact.profile.reload).to be_web_findings_waiting_for_key
    expect(CompanyProfile.distinct.count(:company_id)).to eq(Company.count)
    expect(Email.unprocessed).to exist
    expect(Extraction.count).to eq(0)
  end
end
