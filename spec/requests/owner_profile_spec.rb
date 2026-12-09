require "rails_helper"

# Contact profiles spec, section 3: the Owner profile in Settings. "Your LinkedIn URL" next to the
# Apify key, looked up with the full-profile actor like a Contact profile, Look up again, and
# clearing the URL.
RSpec.describe "Owner profile in Settings", type: :request do
  include ActiveJob::TestHelper

  before do
    apify_setting
    clear_enqueued_jobs
  end

  def save_url(url) = patch(settings_owner_profile_path, params: { linkedin_url: url })
  def section = Nokogiri::HTML(response.body).at_css("#owner-profile")

  describe "in Settings" do
    it "offers Your LinkedIn URL next to the Apify key" do
      get settings_path

      expect(section.at_css("label[for=linkedin_url]").text.squish).to eq("Your LinkedIn URL")
      expect(section.at_css("input#linkedin_url")["value"]).to be_nil
      expect(section.at_css(".op-hint").text.squish).to eq("Save it blank to remove your Owner profile.")
      expect(section.at_css(".op-profile")).to be_nil
    end

    it "shows nothing of it without an Apify key" do
      Setting.current.update!(apify_api_key: nil)

      get settings_path

      expect(section).to be_nil
    end

    it "shows the Owner profile's photo, name, headline and when it was looked up, with Look up again" do
      profile = OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found,
                                     name: "Robin Clark", headline: "Invented headline 2", photo: ApifySpecHelpers::PHOTO,
                                     photo_content_type: "image/jpeg", raw: apify_record("a-full-profile"),
                                     looked_up_at: Time.zone.local(2026, 12, 8, 10))

      get settings_path

      expect(section.at_css("input#linkedin_url")["value"]).to eq("https://www.linkedin.com/in/fixture-2")
      shown = section.at_css(".op-profile")
      expect(shown.at_css("img")["src"]).to eq(settings_owner_profile_photo_path(v: profile.looked_up_at.to_i))
      expect(shown.at_css(".op-name").text.squish).to eq("Robin Clark")
      expect(shown.at_css(".op-headline").text.squish).to eq("Invented headline 2")
      expect(shown.at_css(".op-when").text.squish).to eq("Looked up on LinkedIn 8 Dec 2026.")
      expect(section.at_css("form[action='#{look_up_again_settings_owner_profile_path}'] button").text).to eq("Look up again")
    end

    it "says Apify key failing while it waits on the key" do
      OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :failed,
                           failure_reason: "no_credits")

      get settings_path

      expect(section.at_css(".op-state").text.squish).to eq("Apify key failing")
    end

    it "says while it looks up, and when LinkedIn has no profile at the address" do
      profile = OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2")

      get settings_path
      expect(section.at_css(".op-state").text.squish).to eq("Looking up fixture-2 on LinkedIn. Reload in a minute or so.")

      profile.update!(status: :not_found)
      get settings_path
      expect(section.at_css(".op-state").text.squish).to eq("LinkedIn has no profile at this address")
    end

    it "says why a URL was refused, beside the field, keeping what was typed" do
      save_url "linkedin.com/company/fixture-company-1"
      follow_redirect!

      expect(section.at_css(".op-refused").text).to eq("That isn't a LinkedIn profile address, such as linkedin.com/in/their-name")
      expect(section.at_css("input#linkedin_url")["value"]).to eq("linkedin.com/company/fixture-company-1")
    end
  end

  describe "saving Your LinkedIn URL" do
    it "keeps it, normalised, and starts the lookup" do
      save_url "uk.linkedin.com/in/Fixture-2/?trk=x"

      expect(response).to redirect_to(settings_path(anchor: "owner-profile"))
      expect(OwnerProfile.current).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2",
                                                      status: "looking_up")
      expect(LookUpOwnerProfileJob).to have_been_enqueued.with(OwnerProfile.current)
    end

    it "refuses anything but a LinkedIn profile address, saying so beside the field" do
      save_url "https://www.linkedin.com/company/fixture-company-1"

      expect(OwnerProfile.current).to be_nil
      expect(LookUpOwnerProfileJob).not_to have_been_enqueued
      expect(flash[:owner_profile_refused]).to include("typed" => "https://www.linkedin.com/company/fixture-company-1")
    end

    it "looks up nothing when the same URL is saved again, and points at Look up again" do
      OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found)

      save_url "linkedin.com/in/fixture-2/"

      expect(OwnerProfile.current).to be_found
      expect(LookUpOwnerProfileJob).not_to have_been_enqueued
      expect(flash[:notice]).to eq("That's already your LinkedIn URL. Look up again to refresh your Owner profile.")
    end

    it "replaces what the old URL brought when a new one is saved" do
      OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-9", slug: "fixture-9", status: :found,
                           name: "Someone Else", raw: apify_record("a-full-profile"), photo: ApifySpecHelpers::PHOTO,
                           photo_content_type: "image/jpeg", looked_up_at: 1.day.ago)

      save_url "https://www.linkedin.com/in/fixture-2"

      expect(OwnerProfile.count).to eq(1)
      expect(OwnerProfile.current).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-2", status: "looking_up",
                                                      name: nil, raw: nil, photo: nil, looked_up_at: nil)
      expect(LookUpOwnerProfileJob).to have_been_enqueued.with(OwnerProfile.current)
    end

    it "is refused without an Apify key" do
      Setting.current.update!(apify_api_key: nil)

      save_url "https://www.linkedin.com/in/fixture-2"

      expect(response).to have_http_status(:not_found)
      expect(OwnerProfile.current).to be_nil
    end

    it "isn't available in the Demo" do
      Setting.current.update!(demo_loaded: true)

      save_url "https://www.linkedin.com/in/fixture-2"

      expect(flash[:alert]).to eq("Not available in demo")
      expect(OwnerProfile.current).to be_nil
    end
  end

  describe "an Owner profile that is in" do
    let!(:profile) do
      OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found,
                           name: "Robin Clark", headline: "Invented headline 2", raw: apify_record("a-full-profile"),
                           photo: ApifySpecHelpers::PHOTO, photo_content_type: "image/jpeg", looked_up_at: 1.day.ago)
    end

    it "is looked up again on request, keeping what it shows until the new answer lands" do
      post look_up_again_settings_owner_profile_path

      expect(response).to redirect_to(settings_path(anchor: "owner-profile"))
      expect(profile.reload).to have_attributes(status: "looking_up", headline: "Invented headline 2", photo: ApifySpecHelpers::PHOTO)
      expect(LookUpOwnerProfileJob).to have_been_enqueued.with(profile)
    end

    it "waits for the Apify key when looked up again while it is failing, keeping what it shows" do
      Setting.current.update!(apify_key_failure: "wrong_key")

      post look_up_again_settings_owner_profile_path

      expect(response).to redirect_to(settings_path(anchor: "owner-profile"))
      expect(profile.reload).to have_attributes(status: "failed", failure_reason: "wrong_key", headline: "Invented headline 2")
      expect(LookUpOwnerProfileJob).not_to have_been_enqueued
    end

    it "is deleted, photo and raw record included, when the URL is cleared" do
      save_url ""

      expect(response).to redirect_to(settings_path(anchor: "owner-profile"))
      expect(flash[:notice]).to eq("Removed your Owner profile.")
      expect(OwnerProfile.exists?(profile.id)).to be(false)
      expect(LookUpOwnerProfileJob).not_to have_been_enqueued
    end

    it "isn't looked up again once the Apify key is removed" do
      Setting.current.update!(apify_api_key: nil)

      post look_up_again_settings_owner_profile_path

      expect(response).to have_http_status(:not_found)
      expect(LookUpOwnerProfileJob).not_to have_been_enqueued
    end

    it "serves its photo copy with long cache headers" do
      get settings_owner_profile_photo_path(v: profile.looked_up_at.to_i)

      expect(response).to have_http_status(:ok)
      expect(response.body.b).to eq(ApifySpecHelpers::PHOTO)
      expect(response.media_type).to eq("image/jpeg")
      expect(response.headers["Cache-Control"]).to include("max-age=#{1.year.to_i}")
    end
  end
end
