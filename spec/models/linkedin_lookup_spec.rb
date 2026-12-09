require "rails_helper"

# Agency recruiters are never looked up (ADR 0003; contact profiles spec, section 4): a Contact who
# moves to an Agency keeps their confirmed Contact profile and briefs, but nothing sends them to
# Apify again, whether Look up again, the Apify key catching up, or a lookup queued before the move.
RSpec.describe LinkedinLookup do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:agency) { Agency.create!(name: "Hays") }

  def found_profile(**)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            headline: "Invented headline 1", raw: apify_record("a-full-profile"), **)
  end

  before do
    apify_setting
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ])
  end

  it "hides Look up again for an Agency recruiter, and refuses it" do
    found_profile
    contact.update!(employer: agency)
    clear_enqueued_jobs

    expect(described_class.look_up_again?(contact)).to be(false)
    contact.profile.look_up_again!

    expect(LookUpContactProfileJob).not_to have_been_enqueued
    expect(contact.profile.reload).to have_attributes(status: "found", headline: "Invented headline 1")
  end

  it "leaves an Agency recruiter's profile that waited for the key when the key catches up" do
    found_profile(status: :failed, failure_reason: "no_credits")
    contact.update!(employer: agency)
    stub_apify_key_test
    clear_enqueued_jobs

    perform_enqueued_jobs(only: ApifyKeyCatchUpJob) { ApifyKey.new.test! }

    expect(LookUpContactProfileJob).not_to have_been_enqueued
    expect(contact.profile.reload).to have_attributes(status: "failed", headline: "Invented headline 1")
  end

  it "makes no call for a lookup queued before the Contact moved to an Agency, and shows what it showed before" do
    profile = found_profile
    profile.look_up_again!
    contact.update!(employer: agency)

    perform_enqueued_jobs(only: LookUpContactProfileJob)

    expect(a_request(:post, /api\.apify\.com/)).not_to have_been_made
    expect(profile.reload).to have_attributes(status: "found", headline: "Invented headline 1")
  end

  it "still looks up again someone at a Company who is on no open Interview" do
    found_profile
    contact.interviews.update_all(status: "done")
    opportunity.update_columns(stage: "rejected")

    expect(described_class.look_up_again?(contact)).to be(true)
    expect(described_class.eligible?(contact)).to be(false)
  end
end
