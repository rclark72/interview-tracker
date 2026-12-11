require "rails_helper"

# Contact profiles spec, sections 4 and 5: pasting a Contact's LinkedIn URL, Look up again and
# "Not them".
RSpec.describe "Contact profiles", type: :request do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:from_page) { { "HTTP_REFERER" => opportunity_path(opportunity) } }

  before do
    apify_setting
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ])
    clear_enqueued_jobs
  end

  def paste(url, who = contact) = post(contact_profile_path(who), params: { linkedin_url: url }, headers: from_page)

  describe "pasting their LinkedIn URL" do
    it "confirms it, normalised, and starts the lookup" do
      paste "uk.linkedin.com/in/Fixture-1/?trk=x"

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.profile).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1",
                                                 status: "looking_up")
      expect(LookUpContactProfileJob).to have_been_enqueued.with(contact.profile)
    end

    it "still confirms it while the Apify key is failing, and waits for the key with no call" do
      Setting.current.update!(apify_key_failure: "wrong_key")

      paste "linkedin.com/in/fixture-1"

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.profile).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-1", status: "failed",
                                                 failure_reason: "wrong_key")
      expect(LookUpContactProfileJob).not_to have_been_enqueued
    end

    it "refuses anything but a LinkedIn profile address" do
      paste "https://www.linkedin.com/company/fixture-company-1"

      expect(contact.reload.profile).to be_nil
      expect(LookUpContactProfileJob).not_to have_been_enqueued
      expect(flash[:linkedin_paste]).to include("contact_id" => contact.id)
    end

    it "replaces a URL that LinkedIn had no profile at" do
      contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-9", slug: "fixture-9", status: :not_found)

      paste "https://www.linkedin.com/in/fixture-1"

      expect(contact.reload.profile).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-1", status: "looking_up")
      expect(ContactProfile.count).to eq(1)
      expect(LookUpContactProfileJob).to have_been_enqueued.with(contact.profile)
    end

    it "clears what the old URL brought when a new one is pasted, so none of it shows under the new one" do
      contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-9", slug: "fixture-9", status: :not_found,
                              name: "Someone Else", headline: "Invented headline 9", raw: apify_record("a-full-profile"),
                              photo: ApifySpecHelpers::PHOTO, photo_content_type: "image/jpeg", looked_up_at: 1.day.ago)

      paste "https://www.linkedin.com/in/fixture-1"

      expect(contact.reload.profile).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-1", name: nil, headline: nil,
                                                        raw: nil, photo: nil, photo_content_type: nil, looked_up_at: nil)
    end

    it "is refused for someone at an Agency, who is never looked up" do
      contact.update!(employer: Agency.create!(name: "Hays"))

      paste "https://www.linkedin.com/in/fixture-1"

      expect(response).to have_http_status(:not_found)
      expect(contact.reload.profile).to be_nil
    end

    it "is refused without an Apify key" do
      Setting.current.update!(apify_api_key: nil)

      paste "https://www.linkedin.com/in/fixture-1"

      expect(response).to have_http_status(:not_found)
      expect(contact.reload.profile).to be_nil
    end

    it "isn't available in the Demo" do
      Setting.current.update!(demo_loaded: true)

      paste "https://www.linkedin.com/in/fixture-1"

      expect(flash[:alert]).to eq("Not available in demo")
      expect(contact.reload.profile).to be_nil
    end
  end

  describe "a profile that is in" do
    let!(:profile) do
      contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                              headline: "Invented headline 1", raw: apify_record("a-full-profile"),
                              photo: ApifySpecHelpers::PHOTO, photo_content_type: "image/jpeg", looked_up_at: 1.day.ago)
    end

    it "is looked up again on request, keeping what it shows until the new answer lands" do
      patch contact_profile_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(profile.reload).to have_attributes(status: "looking_up", headline: "Invented headline 1", photo: ApifySpecHelpers::PHOTO)
      expect(LookUpContactProfileJob).to have_been_enqueued.with(profile)
    end

    it "waits for the Apify key when looked up again while it is failing, keeping what it shows" do
      Setting.current.update!(apify_key_failure: "no_credits")

      patch contact_profile_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(profile.reload).to have_attributes(status: "failed", failure_reason: "no_credits", headline: "Invented headline 1")
      expect(LookUpContactProfileJob).not_to have_been_enqueued
    end

    it "is deleted with its photo and raw record by Not them, and its URL remembered" do
      delete contact_profile_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(ContactProfile.exists?(profile.id)).to be(false)
      expect(contact.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ "https://www.linkedin.com/in/fixture-1" ])
    end

    it "serves its photo copy with long cache headers" do
      get contact_profile_photo_path(contact, v: profile.looked_up_at.to_i)

      expect(response).to have_http_status(:ok)
      expect(response.body.b).to eq(ApifySpecHelpers::PHOTO)
      expect(response.media_type).to eq("image/jpeg")
      expect(response.headers["Cache-Control"]).to include("max-age=#{1.year.to_i}")
    end

    it "isn't looked up again once the Apify key is removed" do
      Setting.current.update!(apify_api_key: nil)

      patch contact_profile_path(contact), headers: from_page

      expect(response).to have_http_status(:not_found)
      expect(LookUpContactProfileJob).not_to have_been_enqueued
    end

    it "isn't looked up again once they work for an Agency, whose recruiters are never looked up" do
      contact.update!(employer: Agency.create!(name: "Hays"))

      patch contact_profile_path(contact), headers: from_page

      expect(response).to have_http_status(:not_found)
      expect(profile.reload.status).to eq("found")
      expect(LookUpContactProfileJob).not_to have_been_enqueued
    end

    it "has no photo to serve once there is none" do
      profile.update!(photo: nil, photo_content_type: nil)

      get contact_profile_photo_path(contact)

      expect(response).to have_http_status(:not_found)
    end
  end
end

# Contact profiles spec, section 10: the exact text and links of a person's LinkedIn profile, and
# of the paste box and the lookup's states, under them on the Interview row.
RSpec.describe "Contact profiles on the Interview row", type: :request do
  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let!(:interview) { Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ]) }

  before { apify_setting }

  def person
    get opportunity_path(opportunity)
    Nokogiri::HTML(response.body).at_css(".ir-person")
  end

  def found_profile(record = apify_record("a-full-profile"), **attributes)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            name: "Avery Blake", headline: "Invented headline 1", location: "Invented linkedinText 1",
                            current_title: "Invented position 1", current_company_name: "Invented companyName 1",
                            current_company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1",
                            raw: record, photo: ApifySpecHelpers::PHOTO, photo_content_type: "image/jpeg",
                            looked_up_at: Time.zone.local(2026, 12, 8, 10), **attributes)
  end

  it "offers to paste their LinkedIn URL until a profile is in" do
    form = person.at_css("form.lp-paste")

    expect(form["action"]).to eq(contact_profile_path(contact))
    expect(form.at_css("label").text.squish).to eq("Paste their LinkedIn URL")
    expect(form.at_css("input[name=linkedin_url]")["placeholder"]).to eq("linkedin.com/in/…")
  end

  it "says why a paste was refused under that person, keeping what they pasted" do
    post contact_profile_path(contact), params: { linkedin_url: "linkedin.com/company/x" },
                                        headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    shown = person
    expect(shown.at_css(".lp-refused").text.squish)
      .to eq("That isn't a LinkedIn profile address, such as linkedin.com/in/their-name")
    expect(shown.at_css("form.lp-paste input[name=linkedin_url]")["value"]).to eq("linkedin.com/company/x")
  end

  it "shows the profile, folded, with the headline as their status line" do
    found_profile(apify_record("a-full-profile").merge("about" => "I build freight software."))

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("Invented headline 1")
    expect(shown.at_css("img.ir-av")["src"]).to eq(contact_profile_photo_path(contact, v: contact.profile.looked_up_at.to_i))
    fold = shown.at_css("details.lp")
    expect(fold["open"]).to be_nil
    expect(fold.at_css("summary").text.squish).to eq("LinkedIn profile")
    expect(fold.at_css(".lp-head").text.squish).to eq("Avery Blake Invented headline 1 Invented linkedinText 1")
    expect(fold.at_css(".lp-now").text.squish).to eq("Invented position 1 at Invented companyName 1, since Jun 2026")
    expect(fold.css(".lp-experience li").size).to eq(4)
    expect(fold.at_css(".lp-experience li").text.squish).to eq("Invented position 2, Invented companyName 2 · Jun 2023 – Feb 2026")
    expect(fold.css(".lp-education li").map { _1.text.squish })
      .to eq([ "Invented schoolName 1, Invented degree 1, Invented fieldOfStudy 1 · 2004 - 2023" ])
    expect(fold.at_css(".lp-about").text.squish).to eq("I build freight software.")
    expect(fold.css(".lp-skills li").size).to eq(10)
    expect(fold.at_css(".lp-skills li").text).to eq("Finley")
    link = fold.at_css("a.lp-link")
    expect([ link.text, link["href"] ]).to eq([ "Open on LinkedIn", "https://www.linkedin.com/in/fixture-1" ])
    expect(fold.at_css(".lp-when").text.squish).to eq("From LinkedIn, looked up 8 Dec 2026.")
    expect(fold.css("form").map { [ _1.at_css("button").text, _1["action"], _1.at_css("input[name=_method]")&.[]("value") ] })
      .to eq([ [ "Look up again", contact_profile_path(contact), "patch" ], [ "Not them", contact_profile_path(contact), "delete" ] ])
    expect(shown.at_css("form.lp-paste")).to be_nil
  end

  it "shows initials without a photo, and no About when there is none" do
    found_profile(apify_record("c-full-profile-hidden-last-name"), photo: nil, photo_content_type: nil, name: "Avery X.")

    shown = person
    expect(shown.at_css("img.ir-av")).to be_nil
    expect(shown.at_css(".ir-av").text).to eq("AB")
    expect(shown.at_css(".lp-head").text.squish).to start_with("Avery X.")
    expect(shown.at_css(".lp-about")).to be_nil
  end

  it "says LinkedIn has them at another company, with Not them" do
    found_profile
    company.create_profile!(status: :found, linkedin_url: "https://www.linkedin.com/company/fixture-company-9")

    warning = person.at_css(".lp-elsewhere")
    expect(warning.text.squish).to eq("LinkedIn says they work at Invented companyName 1 Not them")
    expect(warning.at_css("form")["action"]).to eq(contact_profile_path(contact))
  end

  it "says nothing of another company when LinkedIn's matches the Company's LinkedIn page or name" do
    found_profile
    company.create_profile!(status: :found, linkedin_url: "https://www.linkedin.com/company/fixture-company-1/")
    expect(person.at_css(".lp-elsewhere")).to be_nil

    company.profile.update!(linkedin_url: nil)
    company.update!(name: "invented companyname 1")
    expect(person.at_css(".lp-elsewhere")).to be_nil

    company.update!(name: "Invented companyName 1, Inc.")
    expect(person.at_css(".lp-elsewhere")).to be_nil
  end

  it "says it is being looked up" do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1")

    expect(person.at_css(".lp-state").text.squish).to eq("Looking up fixture-1 on LinkedIn. Reload in a minute or so.")
  end

  it "says when LinkedIn has no profile at the address, with the paste box" do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :not_found)

    shown = person
    expect(shown.at_css(".lp-state").text.squish).to eq("LinkedIn has no profile at this address")
    expect(shown.at_css("form.lp-paste")).to be_present
  end

  it "offers the paste box again when LinkedIn has no profile at an address it had one at before" do
    found_profile(status: :not_found)

    shown = person
    expect(shown.at_css(".lp-state").text.squish).to eq("LinkedIn has no profile at this address")
    expect(shown.at_css("form.lp-paste")).to be_present
    expect(shown.at_css("details.lp")).to be_present
  end

  it "says when it couldn't reach LinkedIn, with Look up again, keeping what it showed" do
    found_profile(status: :failed, failure_reason: "couldnt_reach_linkedin")

    shown = person
    expect(shown.at_css(".lp-state").text.squish).to eq("Couldn't reach LinkedIn Look up again")
    expect(shown.at_css("details.lp")).to be_present
  end

  it "says it waits for the Apify key when the key is to blame, linking to it" do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :failed,
                            failure_reason: "no_credits")

    state = person.at_css(".lp-state")
    expect(state.text.squish).to eq("Waiting for your Apify key")
    expect(state.at_css("a")["href"]).to eq(settings_path(anchor: "apify"))
  end

  it "shows nothing of this without an Apify key: names only" do
    Setting.current.update!(apify_api_key: nil)

    shown = person
    expect(shown.text.squish).to eq("AB Avery Blake")
    expect(shown.css("form, details, .lp-state")).to be_empty
  end

  it "keeps showing a profile already in once the Apify key is removed, with Not them but no Look up again" do
    found_profile(status: :failed, failure_reason: "couldnt_reach_linkedin")
    Setting.current.update!(apify_api_key: nil)

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("Invented headline 1")
    expect(shown.at_css("img.ir-av")).to be_present
    expect(shown.at_css("details.lp summary").text).to eq("LinkedIn profile")
    expect(shown.css("details.lp form button").map(&:text)).to eq([ "Not them" ])
    expect(shown.css(".lp-state, .lp-paste, .pm, .lp-key-failing")).to be_empty
  end

  it "keeps showing the profile of someone who moved to an Agency, with Not them but no Look up again" do
    found_profile
    contact.update!(employer: Agency.create!(name: "Hays"))

    expect(person.css("details.lp form button").map(&:text)).to eq([ "Not them" ])
  end

  it "says the Apify key is failing at the top of the profile fold, linking to it" do
    found_profile
    Setting.current.update!(apify_key_failure: "no_credits")

    warning = person.at_css("details.lp > summary + .lp-key-failing")
    expect(warning.text.squish).to eq("Apify key failing")
    expect(warning.at_css("a")["href"]).to eq(settings_path(anchor: "apify"))
  end

  it "offers no paste box or Find on LinkedIn once the Apify key is removed" do
    contact.create_linkedin_search!(first_name: "Avery", last_name: "Blake", status: :failed, failure_reason: "no_credits")
    Setting.current.update!(apify_api_key: nil)

    shown = person
    expect(shown.text.squish).to eq("AB Avery Blake")
    expect(shown.css("form, .pm, .lp-state")).to be_empty
  end

  it "offers no paste box for someone at an Agency, or on no proposed or scheduled Interview short of Interviewing" do
    contact.update!(employer: Agency.create!(name: "Hays"))
    expect(person.at_css("form.lp-paste")).to be_nil

    contact.update!(employer: company)
    interview.update!(status: :cancelled)
    expect(person.at_css("form.lp-paste")).to be_present

    opportunity.update_columns(stage: "screening")
    expect(person.at_css("form.lp-paste")).to be_nil
  end
end
