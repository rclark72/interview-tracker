require "rails_helper"

# Contact profiles spec, section 4: Find on LinkedIn and Search again, This is them, None of these,
# and Not them on a profile confirmed from a Possible match.
RSpec.describe "Possible matches", type: :request do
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

  def matches(*slugs)
    contact.create_linkedin_search!(first_name: "Avery", last_name: "Blake", status: :found)
    slugs.each { contact.possible_matches.create!(linkedin_url: "https://www.linkedin.com/in/#{_1}", slug: _1) }
  end

  describe "Find on LinkedIn" do
    it "runs a name-only search when the Company has no LinkedIn page" do
      post contact_linkedin_search_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.reload.linkedin_search).to have_attributes(status: "searching", company_linkedin_url: nil)
      expect(SearchLinkedinJob).to have_been_enqueued.with(contact.linkedin_search)
    end

    it "searches again after None of these, keeping what was rejected" do
      matches("fixture-1")
      contact.linkedin_search.none_of_these!

      post contact_linkedin_search_path(contact), headers: from_page

      expect(contact.linkedin_search.reload.status).to eq("searching")
      expect(contact.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ "https://www.linkedin.com/in/fixture-1" ])
      expect(SearchLinkedinJob).to have_been_enqueued
    end

    it "waits for the Apify key while it is failing, with no call, rather than being refused" do
      Setting.current.update!(apify_key_failure: "no_credits")

      post contact_linkedin_search_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.reload.linkedin_search).to be_waiting_for_key
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "is refused for an email-only Contact, someone at an Agency, or without an Apify key" do
      email_only = Contact.new(employer: company).tap { _1.add_address("avery@northwind.example") }.tap(&:save!)
      Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ email_only ])
      post contact_linkedin_search_path(email_only), headers: from_page
      expect(response).to have_http_status(:not_found)

      contact.update!(employer: Agency.create!(name: "Hays"))
      post contact_linkedin_search_path(contact), headers: from_page
      expect(response).to have_http_status(:not_found)

      contact.update!(employer: company)
      Setting.current.update!(apify_api_key: nil)
      post contact_linkedin_search_path(contact), headers: from_page
      expect(response).to have_http_status(:not_found)
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "isn't available in the Demo" do
      Setting.current.update!(demo_loaded: true)

      post contact_linkedin_search_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end
  end

  describe "None of these" do
    it "marks the Contact not found and never offers any of them again" do
      matches("fixture-1", "fixture-2")

      delete contact_possible_matches_path(contact), headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.reload.linkedin_search.status).to eq("none_of_these")
      expect(contact.possible_matches).to be_empty
      expect(contact.rejected_linkedin_urls.pluck(:linkedin_url))
        .to contain_exactly("https://www.linkedin.com/in/fixture-1", "https://www.linkedin.com/in/fixture-2")
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end
  end

  describe "This is them" do
    it "confirms the match as their Contact profile and starts the lookup, keeping the others" do
      matches("fixture-1", "fixture-2")

      post contact_profile_path(contact), params: { linkedin_url: "https://www.linkedin.com/in/fixture-2" }, headers: from_page

      expect(contact.reload.profile).to have_attributes(linkedin_url: "https://www.linkedin.com/in/fixture-2", status: "looking_up")
      expect(LookUpContactProfileJob).to have_been_enqueued.with(contact.profile)
      expect(contact.possible_matches.count).to eq(2)
    end

    it "then Not them drops that match, so the others show again" do
      matches("fixture-1", "fixture-2")
      contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found)

      delete contact_profile_path(contact), headers: from_page

      expect(contact.reload.possible_matches.pluck(:slug)).to eq(%w[fixture-1])
      expect(contact.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ "https://www.linkedin.com/in/fixture-2" ])
    end
  end
end

# Contact profiles spec, sections 4 and 10: the exact text and links of the matching states under a
# person on the Interview row, until a profile is in.
RSpec.describe "Possible matches on the Interview row", type: :request do
  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:filter) { "https://www.linkedin.com/company/fixture-company-1" }

  before do
    apify_setting
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ])
  end

  def person
    get opportunity_path(opportunity)
    Nokogiri::HTML(response.body).at_css(".ir-person")
  end

  def search(status: :found, company_linkedin_url: filter, **)
    (contact.linkedin_search || contact.build_linkedin_search)
      .tap { _1.update!(first_name: "Avery", last_name: "Blake", status:, company_linkedin_url:, **) }
  end

  def found(file, **)
    search(**).found!(JSON.parse(file_fixture("apify/#{file}.json").read))
  end

  def buttons(node) = node.css("form").map { [ _1.at_css("button").text.squish, _1["action"], _1.at_css("input[name=_method]")&.[]("value") ] }

  it "says it is searching among people at the Company" do
    search(status: :searching)

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("Looking for them on LinkedIn…")
    expect(shown.at_css(".pm-state").text.squish).to eq("Looking for Avery Blake on LinkedIn among people at Northwind Freight…")
  end

  it "shows A's Possible match with This is them, None of these and the paste box folded beside it" do
    found("a-search-by-company")

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("1 Possible match: is it Avery?")
    expect(shown.at_css(".pm-ask").text.squish).to eq("Is this Avery Blake?")
    expect(shown.at_css(".pm-strangers")).to be_nil
    match = shown.at_css(".pm-list li")
    expect(match.at_css("img.pm-av")["src"]).to eq("https://example.com/fixture-1")
    expect(match.at_css(".pm-av-initials").text).to eq("AB")
    expect(match.at_css(".pm-who").text.squish).to eq("Avery Blake · Invented linkedinText 1")
    expect(match.at_css(".pm-headline").text.squish).to eq("Invented position 1")
    expect(match.at_css(".pm-slug").text.squish).to eq("linkedin.com/in/fixture-1")
    link = match.at_css("a.pm-link")
    expect([ link.text, link["href"] ]).to eq([ "Open on LinkedIn", "https://www.linkedin.com/in/fixture-1" ])
    expect(buttons(match)).to eq([ [ "This is them", contact_profile_path(contact), nil ] ])
    expect(match.at_css("input[name=linkedin_url]")["value"]).to eq("https://www.linkedin.com/in/fixture-1")
    choices = shown.at_css(".pm-choices")
    expect(buttons(choices)).to eq([ [ "None of these", contact_possible_matches_path(contact), "delete" ],
                                     [ "Look up", contact_profile_path(contact), nil ] ])
    expect(choices.at_css("details:not([open]) > summary").text.squish).to eq("Paste their LinkedIn URL")
    expect(choices.at_css("details form.lp-paste")).to be_present
    expect(shown.css("form.lp-paste").size).to eq(1)
  end

  it "opens the folded paste box again when a paste was refused" do
    found("a-search-by-company")
    post contact_profile_path(contact), params: { linkedin_url: "linkedin.com/company/x" },
                                        headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    expect(person.at_css(".pm-choices details[open] form.lp-paste input[name=linkedin_url]")["value"]).to eq("linkedin.com/company/x")
  end

  it "warns that E's name-only search may be strangers" do
    found("e-search-name-only", company_linkedin_url: nil)

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("10 Possible matches, by name only")
    expect(shown.at_css(".pm-strangers").text.squish).to eq("No company filter, so these may be strangers.")
    expect(shown.css(".pm-list li").size).to eq(10)
  end

  it "offers Find on LinkedIn when the Company has no LinkedIn page" do
    shown = person
    expect(shown.at_css(".pm-state").text.squish)
      .to eq("Northwind Freight's Company profile has no LinkedIn page, so the tracker didn't look for Avery on its own.")
    expect(buttons(shown.at_css(".pm"))).to eq([ [ "Find on LinkedIn", contact_linkedin_search_path(contact), nil ] ])
    expect(shown.at_css("form.lp-paste")).to be_present
  end

  it "offers Find on LinkedIn for a first name alone" do
    contact.update!(name: "Avery")
    company.create_profile!(status: :found, linkedin_url: filter)

    shown = person
    expect(shown.at_css(".pm-state").text.squish).to eq("Only a first name is known, so the tracker didn't look for Avery on its own.")
    expect(buttons(shown.at_css(".pm"))).to eq([ [ "Find on LinkedIn", contact_linkedin_search_path(contact), nil ] ])
  end

  it "offers only the paste box for an email-only Contact" do
    contact.update!(name: nil, addresses: [ ContactAddress.new(address: "avery@northwind.example") ])

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("No name yet, so no search")
    expect(shown.at_css(".pm-state").text.squish)
      .to eq("The tracker only knows this Contact's email address. Give them a name to look for them, or paste their profile.")
    expect(shown.css(".pm form")).to be_empty
    expect(shown.at_css("form.lp-paste")).to be_present
  end

  it "says the Contact is not found after None of these, with Search again" do
    found("a-search-by-company")
    contact.linkedin_search.none_of_these!

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("Not found on LinkedIn")
    expect(shown.at_css(".pm-state").text.squish).to eq("You said none of the Possible matches is Avery.")
    expect(buttons(shown.at_css(".pm"))).to eq([ [ "Search again", contact_linkedin_search_path(contact), nil ] ])
    expect(shown.at_css("form.lp-paste")).to be_present
  end

  it "says when the search found no one, with Search again" do
    search.found!([])

    shown = person
    expect(shown.at_css(".ir-slot").text.squish).to eq("Not found on LinkedIn")
    expect(shown.at_css(".pm-state").text.squish).to eq("LinkedIn has no one called Avery Blake at Northwind Freight.")
    expect(buttons(shown.at_css(".pm"))).to eq([ [ "Search again", contact_linkedin_search_path(contact), nil ] ])
  end

  it "says when it couldn't reach LinkedIn, with Search again" do
    search(status: :failed, failure_reason: "couldnt_reach_linkedin")

    shown = person
    expect(shown.at_css(".pm-state").text.squish).to eq("Couldn't reach LinkedIn after a few tries.")
    expect(buttons(shown.at_css(".pm"))).to eq([ [ "Search again", contact_linkedin_search_path(contact), nil ] ])
  end

  it "says the search waits for the Apify key, linking to it" do
    search(status: :failed, failure_reason: "wrong_key")

    state = person.at_css(".pm-state")
    expect(state.text.squish).to eq("Waiting for your Apify key")
    expect(state.at_css("a")["href"]).to eq(settings_path(anchor: "apify"))
  end

  it "shows no matching once a profile is in, but shows it again where LinkedIn has no profile at its address" do
    found("a-search-by-company")
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)
    expect(person.at_css(".pm")).to be_nil

    contact.profile.update!(status: :not_found)
    expect(person.css(".pm-list li").size).to eq(1)

    contact.linkedin_search.none_of_these!
    expect(buttons(person.at_css(".pm"))).to eq([ [ "Search again", contact_linkedin_search_path(contact), nil ] ])
  end

  it "shows no matching in the Demo, or for someone at an Agency" do
    found("a-search-by-company")
    contact.update_columns(employer_type: "Agency", employer_id: Agency.create!(name: "Hays").id)
    expect(person.at_css(".pm")).to be_nil

    contact.update_columns(employer_type: "Company", employer_id: company.id)
    Setting.current.update!(demo_loaded: true)
    expect(person.css(".pm-list form")).to be_empty
  end
end

# Contact profiles spec, sections 4 and 10: a hiring manager on no Interview, or anyone on no
# Interview at Interviewing, is matched under their name in the Company panel's People list, with
# no brief.
RSpec.describe "Possible matches in the People list", type: :request do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "screening", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:from_page) { { "HTTP_REFERER" => opportunity_path(opportunity) } }

  before do
    apify_setting
    Participant.create!(contact:, opportunity:, part: :hiring_manager)
  end

  def people
    get opportunity_path(opportunity)
    Nokogiri::HTML(response.body).at_css(".people")
  end

  it "offers Find on LinkedIn under a hiring manager on no Interview, and runs it" do
    person = people.at_css(".pl-person")
    expect(person.at_css(".pl-name").text.squish).to eq("Avery Blake Hiring manager Merge…")
    expect(person.at_css(".pm-state").text.squish)
      .to eq("Northwind Freight's Company profile has no LinkedIn page, so the tracker didn't look for Avery on its own.")
    expect(person.at_css(".pm form")["action"]).to eq(contact_linkedin_search_path(contact))
    expect(person.at_css("form.lp-paste")).to be_present

    post contact_linkedin_search_path(contact), headers: from_page

    expect(contact.reload.linkedin_search).to have_attributes(status: "searching", company_linkedin_url: nil)
  end

  it "shows their Possible matches with the status line" do
    contact.create_linkedin_search!(first_name: "Avery", last_name: "Blake", status: :searching,
                                    company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
      .found!(JSON.parse(file_fixture("apify/a-search-by-company.json").read))

    person = people.at_css(".pl-person")
    expect(person.at_css(".pl-slot").text.squish).to eq("1 Possible match: is it Avery?")
    expect(person.css(".pm-list li").size).to eq(1)
  end

  it "shows the LinkedIn profile fold once a profile is in, with no brief" do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)
      .replace_with!(apify_record("a-full-profile"), photo: nil, looked_up_at: 1.day.ago)

    person = people.at_css(".pl-person")
    expect(person.at_css(".pl-slot").text.squish).to eq("Invented headline 1")
    expect(person.at_css("details.lp > summary").text.squish).to eq("LinkedIn profile")
    expect(person.at_css(".pm")).to be_nil
    expect(person.text).not_to include("Brief")
  end

  it "keeps showing a profile already in once the Apify key is removed, with no Look up again, and says when it is failing" do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)
      .replace_with!(apify_record("a-full-profile"), photo: nil, looked_up_at: 1.day.ago)
    Setting.current.update!(apify_key_failure: "no_credits")
    expect(people.at_css("details.lp > summary + .lp-key-failing").text.squish).to eq("Apify key failing")

    Setting.current.update!(apify_api_key: nil, apify_key_failure: nil)
    person = people.at_css(".pl-person")
    expect(person.at_css(".pl-slot").text.squish).to eq("Invented headline 1")
    expect(person.css("details.lp form button").map(&:text)).to eq([ "Not them" ])
    expect(person.css(".lp-state, .lp-paste, .pm, .lp-key-failing")).to be_empty
  end

  it "leaves a hiring manager on an Interview to their Interview row" do
    Interview.create!(opportunity:, kind: :technical, status: :done, starts_at: 1.day.ago, contacts: [ contact ])

    expect(people.at_css(".pm")).to be_nil
    expect(Nokogiri::HTML(response.body).at_css(".ir-person .pm")).to be_present
  end

  it "shows no matching for someone else in the People list, at an Agency, or without an Apify key" do
    Participant.create!(contact: Contact.create!(name: "Jo Park", employer: company), opportunity:, part: :recruiter)
    expect(people.css(".pm").size).to eq(1)

    contact.update!(employer: Agency.create!(name: "Hays"))
    expect(people.at_css(".pm")).to be_nil

    contact.update!(employer: company)
    Setting.current.update!(apify_api_key: nil)
    expect(people.at_css(".pm")).to be_nil
  end

  it "matches anyone on no Interview once the Opportunity is at Interviewing, once each" do
    recruiter = Contact.create!(name: "Jo Park", employer: company)
    Participant.create!(contact: recruiter, opportunity:, part: :recruiter)
    Participant.create!(contact:, opportunity:, part: :recruiter)
    expect(people.css(".pm").size).to eq(1)

    opportunity.update_columns(stage: "interviewing")
    expect(people.css(".pm").size).to eq(2)
    post contact_linkedin_search_path(recruiter), headers: from_page
    expect(recruiter.reload.linkedin_search).to have_attributes(status: "searching")
  end

  it "shows no matching, and refuses Find on LinkedIn, once the Opportunity is closed" do
    opportunity.update_columns(stage: "rejected")

    expect(people.at_css(".pm")).to be_nil
    post contact_linkedin_search_path(contact), headers: from_page
    expect(response).to have_http_status(:not_found)
  end
end
