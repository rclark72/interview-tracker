require "rails_helper"

# Contact profiles spec, section 4: when the search for Possible matches runs on its own, and what
# a name, Company or Agency change, or a Company merge, does to it.
RSpec.describe LinkedinSearch do
  include ActiveJob::TestHelper

  let(:company) { company_on_linkedin("Northwind Freight", "fixture-company-1") }
  # Short of Interviewing, where everyone taking part is due a search ("at Interviewing" below).
  let(:opportunity) { Opportunity.start!(stage: "screening", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }

  before { apify_setting }

  def company_on_linkedin(name, page)
    Company.create!(name:).tap do
      _1.create_profile!(status: :found, linkedin_url: ("https://www.linkedin.com/company/#{page}/" if page))
    end
  end

  def put_on_interview(who = contact, status: :proposed)
    Interview.create!(opportunity:, kind: :technical, status:, starts_at: (1.day.ago if status == :done), contacts: [ who ])
  end

  def with_matches(who = contact, *slugs)
    who.reload.linkedin_search.update!(status: :found)
    slugs.each { who.possible_matches.create!(linkedin_url: "https://www.linkedin.com/in/#{_1}", slug: _1) }
    clear_enqueued_jobs
  end

  describe "on its own" do
    it "searches someone with a full name at a Company on LinkedIn once they are put on an Interview" do
      put_on_interview

      expect(contact.linkedin_search).to have_attributes(status: "searching", first_name: "Avery", last_name: "Blake",
                                                         company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
      expect(SearchLinkedinJob).to have_been_enqueued.with(contact.linkedin_search).once
    end

    it "splits the name at the last space" do
      contact.update!(name: "Mary Ann Okafor")
      put_on_interview

      expect(contact.linkedin_search).to have_attributes(first_name: "Mary Ann", last_name: "Okafor")
    end

    it "doesn't search on its own when the Company has no LinkedIn page: Find on LinkedIn is for that" do
      contact.update!(employer: company_on_linkedin("Contoso", nil))
      put_on_interview

      expect(contact.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "never searches for an email-only Contact, until a name arrives" do
      contact = Contact.new(employer: company).tap { _1.add_address("avery@northwind.example") }.tap(&:save!)
      put_on_interview(contact)
      expect(contact.reload.linkedin_search).to be_nil

      contact.update!(name: "Avery")
      expect(contact.reload.linkedin_search).to be_nil

      contact.update!(name: "Avery Blake")
      expect(contact.reload.linkedin_search).to be_present
      expect(SearchLinkedinJob).to have_been_enqueued.once
    end

    it "doesn't search someone on no proposed or scheduled Interview, at an Agency, or without an Apify key" do
      put_on_interview(status: :done)
      expect(contact.reload.linkedin_search).to be_nil

      agency_contact = Contact.create!(name: "Sam Patel", employer: Agency.create!(name: "Hays"))
      put_on_interview(agency_contact)
      expect(agency_contact.reload.linkedin_search).to be_nil

      Setting.current.update!(apify_api_key: nil)
      other = Contact.create!(name: "Jo Park", employer: company)
      put_on_interview(other)
      expect(other.reload.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "doesn't search again on a second Interview, or for someone with a Contact profile" do
      put_on_interview
      put_on_interview
      expect(SearchLinkedinJob).to have_been_enqueued.once

      other = Contact.create!(name: "Jo Park", employer: company)
      other.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-3", slug: "fixture-3", status: :found)
      put_on_interview(other)
      expect(other.reload.linkedin_search).to be_nil
    end

    it "searches those already on an Interview once their Company's profile finds its LinkedIn page" do
      contact.update!(employer: company_on_linkedin("Contoso", nil))
      put_on_interview
      expect(contact.reload.linkedin_search).to be_nil

      contact.company.profile.update!(linkedin_url: "https://www.linkedin.com/company/fixture-company-2")

      expect(contact.reload.linkedin_search).to have_attributes(company_linkedin_url: "https://www.linkedin.com/company/fixture-company-2")
    end

    it "searches with the company filter once the Company's profile finds its LinkedIn page, after a name-only search" do
      contact.update!(employer: company_on_linkedin("Contoso", nil))
      put_on_interview
      described_class.start!(contact.reload)
      expect(contact.reload.linkedin_search).to be_name_only

      contact.company.profile.update!(linkedin_url: "https://www.linkedin.com/company/fixture-company-2")

      expect(contact.reload.linkedin_search)
        .to have_attributes(status: "searching", company_linkedin_url: "https://www.linkedin.com/company/fixture-company-2")
    end

    it "searches nothing in the Demo" do
      Setting.current.update!(demo_loaded: true)
      put_on_interview

      expect(contact.reload.linkedin_search).to be_nil
    end
  end

  describe "a hiring manager" do
    def make_hiring_manager(who = contact, of: opportunity)
      Participant.create!(contact: who, opportunity: of, part: :hiring_manager)
    end

    it "is searched on their own once given the hiring manager part on an open Opportunity, on no Interview" do
      make_hiring_manager

      expect(contact.reload.linkedin_search).to have_attributes(status: "searching", first_name: "Avery", last_name: "Blake",
                                                                company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
      expect(SearchLinkedinJob).to have_been_enqueued.with(contact.linkedin_search).once
    end

    it "waits for the Apify key while it is failing, with no call" do
      Setting.current.update!(apify_key_failure: "no_credits")
      make_hiring_manager

      expect(contact.reload.linkedin_search).to have_attributes(status: "failed", failure_reason: "no_credits")
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "isn't searched with no Apify key saved" do
      Setting.current.update!(apify_api_key: nil)
      make_hiring_manager

      expect(contact.reload.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "isn't searched on a closed Opportunity, or for any other part" do
      make_hiring_manager(of: Opportunity.start!(stage: "rejected", company:))
      Participant.create!(contact:, opportunity:, part: :recruiter)

      expect(contact.reload.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "isn't searched on an Opportunity merged into another" do
      kept = Opportunity.start!(stage: "interviewing", company:)
      opportunity.update!(merged_into: kept)
      make_hiring_manager

      expect(contact.reload.linkedin_search).to be_nil
    end
  end

  describe "at Interviewing" do
    it "searches anyone given any part in an Opportunity at Interviewing, on no Interview" do
      Participant.create!(contact:, opportunity: Opportunity.start!(stage: "interviewing", company:), part: :recruiter)

      expect(contact.reload.linkedin_search).to have_attributes(status: "searching", first_name: "Avery", last_name: "Blake")
      expect(SearchLinkedinJob).to have_been_enqueued.with(contact.linkedin_search).once
    end

    it "searches everyone taking part once the Opportunity reaches Interviewing, past Interviews included" do
      Participant.create!(contact:, opportunity:, part: :recruiter)
      interviewed = Contact.create!(name: "Jo Park", employer: company)
      put_on_interview(interviewed, status: :done)
      at_agency = Contact.create!(name: "Sam Patel", employer: Agency.create!(name: "Hays"))
      Participant.create!(contact: at_agency, opportunity:, part: :recruiter)
      expect(LinkedinSearch.count).to eq(0)

      StageChanges.by_hand!(opportunity, "interviewing")

      expect(LinkedinSearch.pluck(:contact_id)).to contain_exactly(contact.id, interviewed.id)
      expect(SearchLinkedinJob).to have_been_enqueued.twice
    end

    it "isn't searched on an Opportunity merged into another" do
      merged = Opportunity.start!(stage: "interviewing", company:)
      merged.update!(merged_into: Opportunity.start!(stage: "interviewing", company:))
      Participant.create!(contact:, opportunity: merged, part: :recruiter)

      expect(contact.reload.linkedin_search).to be_nil
    end
  end

  describe "a name or Company change" do
    before do
      put_on_interview
      with_matches(contact, "fixture-1", "fixture-2")
      contact.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-9")
    end

    it "drops the Possible matches and searches again for a new name, remembering the rejected URLs" do
      contact.update!(name: "Avery Blake-Okafor")

      expect(contact.reload.possible_matches).to be_empty
      expect(contact.reload.linkedin_search).to have_attributes(status: "searching", last_name: "Blake-Okafor")
      expect(SearchLinkedinJob).to have_been_enqueued.with(contact.linkedin_search)
      expect(contact.rejected_linkedin_urls.count).to eq(1)
    end

    it "drops the Possible matches and searches again at a new Company" do
      contact.update!(employer: company_on_linkedin("Contoso", "fixture-company-2"))

      expect(contact.reload.possible_matches).to be_empty
      expect(contact.reload.linkedin_search)
        .to have_attributes(status: "searching", company_linkedin_url: "https://www.linkedin.com/company/fixture-company-2")
      expect(SearchLinkedinJob).to have_been_enqueued.with(contact.linkedin_search)
    end

    it "drops them and offers Find on LinkedIn when the new Company has no LinkedIn page" do
      contact.update!(employer: company_on_linkedin("Contoso", nil))

      expect(contact.reload.possible_matches).to be_empty
      expect(contact.reload.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "stops the search and drops the Possible matches on a move to an Agency, keeping a confirmed profile" do
      profile = contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)

      contact.update!(employer: Agency.create!(name: "Hays"))

      expect(contact.reload.possible_matches).to be_empty
      expect(contact.reload.linkedin_search).to be_nil
      expect(contact.profile).to eq(profile)
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "searches nothing when a confirmed Contact profile is kept" do
      contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)

      contact.update!(employer: company_on_linkedin("Contoso", "fixture-company-2"))

      expect(contact.reload.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
      expect(LookUpContactProfileJob).not_to have_been_enqueued
    end

    it "leaves everything as it is on any other change" do
      contact.add_address("avery@northwind.example")
      contact.save!

      expect(contact.possible_matches.count).to eq(2)
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end
  end

  describe "a Contact merge" do
    let(:other) { Contact.create!(name: "Avery J. Blake", employer: company) }

    it "keeps the other Contact's search when the kept one has none, so its Possible matches show" do
      contact # on no Interview, so never searched
      put_on_interview(other)
      with_matches(other, "fixture-1")

      HandMerge.new(contact, other).merge!

      expect(contact.reload.linkedin_search).to have_attributes(status: "found")
      expect(contact.possible_matches.pluck(:slug)).to eq(%w[fixture-1])
    end

    it "never offers a URL either Contact rejected" do
      put_on_interview
      with_matches(contact, "fixture-1")
      put_on_interview(other)
      with_matches(other, "fixture-2")
      contact.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2")
      other.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-1")

      HandMerge.new(contact, other).merge!

      expect(contact.reload.possible_matches).to be_empty
    end
  end

  describe "a Company merge" do
    it "isn't a Company change: the Possible matches stay and nothing is searched" do
      other_company = company_on_linkedin("Northwind", "fixture-company-1")
      contact.update!(employer: other_company)
      put_on_interview
      with_matches(contact, "fixture-1")

      HandMerge.new(company, other_company).merge!

      expect(contact.reload).to have_attributes(employer: company)
      expect(contact.possible_matches.pluck(:slug)).to eq(%w[fixture-1])
      expect(contact.linkedin_search.status).to eq("found")
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "searches someone who becomes due because the kept Company has a LinkedIn page" do
      other_company = company_on_linkedin("Northwind", nil)
      contact.update!(employer: other_company)
      put_on_interview
      expect(contact.reload.linkedin_search).to be_nil

      HandMerge.new(company, other_company).merge!

      expect(contact.reload.linkedin_search).to have_attributes(company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
      expect(SearchLinkedinJob).to have_been_enqueued.once
    end
  end
end
