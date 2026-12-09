require "rails_helper"

# Contact profiles spec, section 4: searching LinkedIn for a Contact's Possible matches with the
# search actor, on the scrubbed fixtures (section 12).
RSpec.describe SearchLinkedinJob do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:search_runs) { "#{ApifySpecHelpers::API}/acts/#{ApifyClient::SEARCH_ACTOR}/runs" }

  before { apify_setting }

  def search(company_linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
    contact.create_linkedin_search!(first_name: "Avery", last_name: "Blake", company_linkedin_url:)
  end

  it "keeps the Possible match of A's search filtered by Company, and deletes the run" do
    stub_apify_search(JSON.parse(file_fixture("apify/a-search-by-company.json").read))

    described_class.perform_now(search)

    expect(contact.linkedin_search.reload.status).to eq("found")
    expect(contact.possible_matches.map { _1.slice(:linkedin_url, :slug, :name, :headline, :location, :photo_url).symbolize_keys })
      .to eq([ { linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", name: "Avery Blake",
                 headline: "Invented position 1", location: "Invented linkedinText 1",
                 photo_url: "https://example.com/fixture-1" } ])
    expect(WebMock).to have_requested(:post, search_runs).with(
      query: hash_including({}),
      body: { profileScraperMode: "Short", firstName: "Avery", lastName: "Blake",
              currentCompanies: [ "https://www.linkedin.com/company/fixture-company-1" ], strictSearch: true, maxPages: 1 }.to_json
    )
    expect_apify_run_deleted
  end

  it "keeps E's name-only search, every stranger in LinkedIn's order, minus URLs said not to be them" do
    contact.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2")
    stub_apify_search(JSON.parse(file_fixture("apify/e-search-name-only.json").read))

    described_class.perform_now(search(company_linkedin_url: nil))

    expect(contact.possible_matches.order(:position).pluck(:slug)).to eq(%w[fixture-1 fixture-3 fixture-4 fixture-5
                                                                           fixture-6 fixture-7 fixture-8 fixture-9 fixture-10])
    expect(WebMock).to have_requested(:post, search_runs).with(
      query: hash_including({}),
      body: { profileScraperMode: "Short", firstName: "Avery", lastName: "Blake", strictSearch: true, maxPages: 1 }.to_json
    )
  end

  it "finds no one when LinkedIn has no results" do
    stub_apify_search([])

    described_class.perform_now(search)

    expect(contact.linkedin_search.reload.status).to eq("found")
    expect(contact.possible_matches).to be_empty
  end

  it "replaces the Possible matches an earlier search kept" do
    contact.possible_matches.create!(linkedin_url: "https://www.linkedin.com/in/fixture-7", slug: "fixture-7")
    stub_apify_search(JSON.parse(file_fixture("apify/a-search-by-company.json").read))

    described_class.perform_now(search)

    expect(contact.possible_matches.pluck(:slug)).to eq(%w[fixture-1])
  end

  it "drops an answer to a search the Contact's name or Company change replaced" do
    stub_apify_search(JSON.parse(file_fixture("apify/a-search-by-company.json").read))
    old = search
    old.destroy!

    described_class.perform_now(old)

    expect(contact.possible_matches).to be_empty
    expect_apify_run_deleted
  end

  it "says it couldn't reach LinkedIn after a few tries" do
    stub_apify_failure(:rate_limited, actor: ApifyClient::SEARCH_ACTOR)

    perform_enqueued_jobs { described_class.perform_later(search) }

    expect(contact.linkedin_search.reload).to have_attributes(status: "failed", failure_reason: "couldnt_reach_linkedin")
  end

  it "waits for the Apify key when the key is to blame, with no retry" do
    stub_apify_failure(:no_credits, actor: ApifyClient::SEARCH_ACTOR)

    described_class.perform_now(search)

    expect(contact.linkedin_search.reload).to have_attributes(status: "failed", failure_reason: "no_credits")
    expect(described_class).not_to have_been_enqueued
  end

  it "makes no call while the Apify key is failing" do
    Setting.current.update!(apify_key_failure: "wrong_key")

    described_class.perform_now(search)

    expect(contact.linkedin_search.reload).to have_attributes(status: "failed", failure_reason: "wrong_key")
    expect(WebMock).not_to have_requested(:any, /api\.apify\.com/)
  end

  it "searches nothing in the Demo" do
    Setting.current.update!(demo_loaded: true)

    described_class.perform_now(search)

    expect(WebMock).not_to have_requested(:any, /api\.apify\.com/)
  end
end
