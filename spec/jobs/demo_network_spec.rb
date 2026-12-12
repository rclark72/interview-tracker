require "rails_helper"

# Nothing leaves the machine in the Demo (onboarding spec, sections 8 and 9): every scheduled job
# makes no request with no keys saved, and once an LLM key is, only Company profile lookups reach
# it, never a Contact's web findings or an Interviewer brief, whose demo ones are written in advance
# (contact profiles spec, section 11). The Apify jobs make none even with an Apify key saved, whose
# test is the only call to Apify (section 12). Brandfetch logos, which the browser fetches, are
# spec/requests/demo_mode_spec.rb's.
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

  it "makes only Company profile lookups once an LLM key is saved, and extracts nothing, looks no one up on the web and writes no brief" do
    # The Demo's profiles and briefs, as if each had waited on the LLM key, for LlmKeyCatchUpJob.
    ContactProfile.update_all(web_findings_status: :waiting_for_key)
    InterviewerBrief.update_all(status: :waiting_for_key)
    Setting.current.update!(anthropic_api_key: "sk-ant-spec")
    Setting.current.update!(anthropic_key_can_search: "yes")

    expect { run_every_scheduled_job }.not_to change { InterviewerBrief.pluck(:content, :written_at) }

    expect(requests).to be_present
    expect(requests.map { _1.uri.host }.uniq).to eq([ "api.anthropic.com" ])
    expect(requests.map { JSON.parse(_1.body)["tools"].to_a.map { |tool| tool["name"] } }).to all(include("web_search"))
    expect(requests.map { JSON.parse(_1.body)["model"] }.uniq).to eq([ Setting.current.llm_model ])
    expect(ContactProfile.all).to all(be_web_findings_waiting_for_key)
    expect(CompanyProfile.distinct.count(:company_id)).to eq(Company.unmerged.count)
    expect(Email.unprocessed).to exist
    expect(Extraction.count).to eq(0)
  end

  it "makes no request to Apify from its searches, lookups and catch-up, even with an Apify key saved" do
    Setting.current.update!(apify_api_key: "apify_api_spec", apify_search_everyone_due: true)
    contact = Contact.joins(:interviews).merge(Interview.open_status).first
    waiting = { status: :failed, failure_reason: "no_credits" }
    profile = contact.profile.tap { _1.update!(**waiting) }
    owner = OwnerProfile.current.tap { _1.update!(**waiting) }
    search = contact.create_linkedin_search!(first_name: "Avery", last_name: "Blake", **waiting)

    run_every_scheduled_job
    perform_enqueued_jobs do
      ApifyKeyCatchUpJob.perform_later
      LookUpContactProfileJob.perform_later(profile)
      LookUpOwnerProfileJob.perform_later(owner)
      SearchLinkedinJob.perform_later(search)
    end

    expect(requests.map { _1.uri.host }).not_to include("api.apify.com")
  end

  it "runs only the free test of an Apify key saved in the Demo, and catches nothing up" do
    stub_apify_key_test
    Setting.current.update!(apify_api_key: "apify_api_spec")
    ContactProfile.first.update!(status: :failed, failure_reason: "no_credits")

    expect {
      perform_enqueued_jobs { ApifyKey.new.test! }
    }.not_to change { [ ContactProfile.pluck(:status, :raw), LinkedinSearch.count, OwnerProfile.current.raw ] }

    expect(requests.map { [ _1.method, _1.uri.host, _1.uri.path ] })
      .to contain_exactly([ :get, "api.apify.com", "/v2/users/me" ], [ :get, "api.apify.com", "/v2/users/me/limits" ])
    expect(ApifyKey.new).to be_works
  end
end
