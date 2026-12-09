require "rails_helper"

# Contact profiles spec, section 5: looking up a confirmed Contact profile with the full-profile
# actor, on the scrubbed fixtures (section 12).
RSpec.describe LookUpContactProfileJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:profile) { contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1") }
  let(:record) { apify_record("a-full-profile") }
  # The record's 200-pixel photo, the small copy kept.
  let(:photo_url) { "https://example.com/fixture-9" }

  before { apify_setting }

  it "fills the profile from LinkedIn's record, keeps a small copy of the photo, and deletes the run" do
    stub_apify_profile(record)
    stub_profile_photo(photo_url)

    travel_to Time.zone.local(2026, 12, 9, 10) do
      described_class.perform_now(profile)
    end

    expect(profile.reload).to have_attributes(
      status: "found", name: "Avery Blake", headline: "Invented headline 1", location: "Invented linkedinText 1",
      current_title: "Invented position 1", current_company_name: "Invented companyName 1",
      current_company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1",
      looked_up_at: Time.zone.local(2026, 12, 9, 10), failure_reason: nil,
      photo: ApifySpecHelpers::PHOTO, photo_content_type: "image/jpeg"
    )
    expect(profile.raw).to eq(record)
    expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{ApifyClient::PROFILE_ACTOR}/runs")
      .with(query: hash_including({}), body: { profileScraperMode: "Profile details no email ($4 per 1k)",
                                               queries: [ "https://www.linkedin.com/in/fixture-1" ] }.to_json)
    expect_apify_run_deleted
  end

  it "looks up the web findings once the profile has arrived (section 6)" do
    stub_apify_profile(record)
    stub_profile_photo(photo_url)

    expect { described_class.perform_now(profile) }.to have_enqueued_job(LookUpWebFindingsJob).with(profile)
    expect(profile.reload).to be_web_findings_looking_up
  end

  it "keeps no photo when the record has none, so initials show" do
    stub_apify_profile(record.merge("profilePicture" => nil, "photo" => nil))

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(status: "found", photo: nil, photo_content_type: nil)
    expect(WebMock).not_to have_requested(:get, /example\.com/)
  end

  it "keeps no photo when LinkedIn's link has expired" do
    stub_apify_profile(record)
    stub_request(:get, photo_url).to_return(status: 404, body: "")

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(status: "found", photo: nil)
  end

  it "keeps no photo that isn't a plain image, such as an SVG, which could carry script" do
    stub_apify_profile(record)
    stub_profile_photo(photo_url, body: "<svg/>", content_type: "image/svg+xml")

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(status: "found", photo: nil)
  end

  it "shows C's hidden last name as LinkedIn gives it, and fills a Contact's blank name with it" do
    contact = Contact.new(employer: company).tap { _1.add_address("avery@northwind.example") }.tap(&:save!)
    profile = contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1")
    stub_apify_profile(apify_record("c-full-profile-hidden-last-name"))
    stub_profile_photo(photo_url)

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(status: "found", name: "Avery X.")
    expect(contact.reload.name).to eq("Avery X.")
    expect_apify_run_deleted
  end

  it "never changes a Contact's name they already have" do
    contact.update!(name: "Avery Xu")
    stub_apify_profile(apify_record("c-full-profile-hidden-last-name"))
    stub_profile_photo(photo_url)

    described_class.perform_now(profile)

    expect(profile.reload.name).to eq("Avery X.")
    expect(contact.reload.name).to eq("Avery Xu")
  end

  context "when it was looked up before" do
    before do
      stub_apify_profile(record)
      stub_profile_photo(photo_url)
      described_class.perform_now(profile)
      profile.update!(status: :looking_up)
      WebMock.reset!
    end

    it "replaces everything on Look up again, photo included" do
      stub_apify_profile(record.merge("headline" => "A new headline", "profilePicture" => nil, "photo" => nil, "currentPosition" => [],
                                       "experience" => []))

      described_class.perform_now(profile)

      expect(profile.reload).to have_attributes(status: "found", headline: "A new headline", photo: nil,
                                                current_title: nil, current_company_name: nil)
      expect(profile.raw["headline"]).to eq("A new headline")
      expect_apify_run_deleted
    end

    it "is not found when LinkedIn has no profile at the address, keeping what it showed" do
      stub_apify_profile(nil)

      expect { described_class.perform_now(profile) }.not_to(change { profile.reload.looked_up_at })

      expect(LookUpWebFindingsJob).to have_been_enqueued.once # by the lookup before, not this one

      expect(profile.reload).to have_attributes(status: "not_found", headline: "Invented headline 1", photo: ApifySpecHelpers::PHOTO)
      expect_apify_run_deleted
    end

    it "tries again when it couldn't reach LinkedIn, then says so, keeping what it showed" do
      stub_apify_failure(:timed_out)

      expect { perform_enqueued_jobs { described_class.perform_later(profile) } }.not_to(change { profile.reload.looked_up_at })

      expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{ApifyClient::PROFILE_ACTOR}/runs")
        .with(query: hash_including({})).times(LookUpContactProfileJob::ATTEMPTS)
      expect(profile.reload).to have_attributes(status: "failed", failure_reason: "couldnt_reach_linkedin",
                                                headline: "Invented headline 1")
      expect(WebMock).to have_requested(:delete, "#{ApifySpecHelpers::API}/actor-runs/#{ApifySpecHelpers::RUN_ID}")
        .times(LookUpContactProfileJob::ATTEMPTS)
    end

    it "waits for the Apify key when the key is to blame, at once and keeping what it showed" do
      stub_apify_failure(:no_credits)

      perform_enqueued_jobs { described_class.perform_later(profile) }

      expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{ApifyClient::PROFILE_ACTOR}/runs")
        .with(query: hash_including({})).once
      expect(profile.reload).to have_attributes(status: "failed", failure_reason: "no_credits", headline: "Invented headline 1")
      expect(ApifyKey.new).to be_failing
    end
  end

  it "finishes quietly when Not them deleted the profile while it was looked up, still deleting the run" do
    contact.update!(name: nil, addresses: [ ContactAddress.new(address: "avery@example.com") ])
    stub_apify_profile(record)
    stub_profile_photo(photo_url)
    stub_request(:get, "#{ApifySpecHelpers::API}/actor-runs/#{ApifySpecHelpers::RUN_ID}").with(query: hash_including({}))
      .to_return do
        profile.not_them!
        { status: 200, headers: { "Content-Type" => "application/json" },
          body: { data: { id: ApifySpecHelpers::RUN_ID, status: "SUCCEEDED", defaultDatasetId: ApifySpecHelpers::DATASET_ID } }.to_json }
      end

    perform_enqueued_jobs { described_class.perform_later(profile) }

    expect(ContactProfile.where(contact:)).to be_empty
    expect(contact.reload.name).to be_nil
    expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{ApifyClient::PROFILE_ACTOR}/runs")
      .with(query: hash_including({})).once
    expect_apify_run_deleted
  end

  it "waits for the Apify key with no call while the key is failing" do
    ApifyKey.new.failing!(:wrong_key)

    described_class.perform_now(profile)

    expect(profile.reload).to have_attributes(status: "failed", failure_reason: "wrong_key")
    expect(WebMock).not_to have_requested(:any, /api\.apify\.com/)
  end

  it "makes no call in the Demo" do
    Setting.current.update!(demo_loaded: true)

    described_class.perform_now(profile)

    expect(WebMock).not_to have_requested(:any, /api\.apify\.com/)
  end
end
