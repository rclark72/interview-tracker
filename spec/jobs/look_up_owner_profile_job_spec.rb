require "rails_helper"

# Contact profiles spec, section 3: the Owner profile is looked up with the full-profile actor, as a
# Contact profile is (section 5), on the scrubbed fixtures (section 12).
RSpec.describe LookUpOwnerProfileJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:profile) { OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1") }
  let(:record) { apify_record("a-full-profile") }

  before { apify_setting }

  # The run's GET answers once the actor has finished, after block has run meanwhile.
  def while_the_actor_runs(&block)
    stub_request(:get, "#{ApifySpecHelpers::API}/actor-runs/#{ApifySpecHelpers::RUN_ID}").with(query: hash_including({}))
      .to_return do
        block.call
        { status: 200, headers: { "Content-Type" => "application/json" },
          body: { data: { id: ApifySpecHelpers::RUN_ID, status: "SUCCEEDED", defaultDatasetId: ApifySpecHelpers::DATASET_ID } }.to_json }
      end
  end

  it "fills the Owner profile from LinkedIn's record, with a small copy of the photo, and deletes the run" do
    stub_apify_profile(record)
    stub_profile_photo("https://example.com/fixture-9")

    travel_to Time.zone.local(2026, 12, 9, 10) do
      described_class.perform_now(profile)
    end

    expect(profile.reload).to have_attributes(
      status: "found", name: "Avery Blake", headline: "Invented headline 1", looked_up_at: Time.zone.local(2026, 12, 9, 10),
      photo: ApifySpecHelpers::PHOTO, photo_content_type: "image/jpeg"
    )
    expect(profile.raw).to eq(record)
    expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{ApifyClient::PROFILE_ACTOR}/runs")
      .with(query: hash_including({}), body: { profileScraperMode: "Profile details no email ($4 per 1k)",
                                               queries: [ "https://www.linkedin.com/in/fixture-1" ] }.to_json)
    expect_apify_run_deleted
  end

  it "waits for the Apify key when the key is to blame, keeping what it showed, and marks the key failing" do
    profile.update!(status: :found, headline: "Invented headline 1", raw: record)
    profile.look_up_again!
    stub_apify_failure(:wrong_key)

    perform_enqueued_jobs { described_class.perform_later(profile) }

    expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{ApifyClient::PROFILE_ACTOR}/runs")
      .with(query: hash_including({})).once
    expect(profile.reload).to have_attributes(status: "failed", failure_reason: "wrong_key", headline: "Invented headline 1",
                                              display_state: :waiting_for_key)
    expect(ApifyKey.new.failure).to eq(:wrong_key)
  end

  it "finishes quietly when the owner cleared the URL while it was looked up, still deleting the run" do
    stub_apify_profile(record)
    stub_profile_photo("https://example.com/fixture-9")
    while_the_actor_runs { OwnerProfile.clear! }

    perform_enqueued_jobs { described_class.perform_later(profile) }

    expect(OwnerProfile.current).to be_nil
    expect_apify_run_deleted
  end

  it "leaves a URL saved while it was looked up to that URL's own lookup" do
    stub_apify_profile(record)
    stub_profile_photo("https://example.com/fixture-9")
    while_the_actor_runs { OwnerProfile.save_url!("https://www.linkedin.com/in/fixture-2") }

    described_class.perform_now(profile)

    expect(OwnerProfile.current).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-2", status: "looking_up",
                                                    name: nil, raw: nil)
    expect_apify_run_deleted
  end

  it "makes no call in the Demo" do
    Setting.current.update!(demo_loaded: true)

    described_class.perform_now(profile)

    expect(WebMock).not_to have_requested(:any, /api\.apify\.com/)
  end
end
