require "rails_helper"

# Contact profiles spec, section 9: what waited while the Apify key was failing catches up once a
# test passes, in order: the Owner profile, then Contact profile lookups, then searches. A first key
# (or one added after the last was removed) also searches everyone who would have been searched on
# their own.
RSpec.describe ApifyKeyCatchUpJob do
  include ActiveJob::TestHelper

  let(:company) do
    Company.create!(name: "Northwind Freight").tap do
      _1.create_profile!(status: :found, linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
    end
  end
  # Short of Interviewing, where everyone taking part is due a search.
  let(:opportunity) { Opportunity.start!(stage: "screening", company:) }

  def person(name, interview: :proposed, starts_at: nil, on: opportunity)
    Contact.create!(name:, employer: company).tap do |contact|
      Interview.create!(opportunity: on, kind: :technical, status: interview, starts_at:, contacts: [ contact ])
    end
  end

  def profile(contact, slug, **)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :failed, failure_reason: "no_credits", **)
  end

  def searched(contact, **)
    contact.create_linkedin_search!(first_name: contact.name.split.first, last_name: contact.name.split.last,
                                    company_linkedin_url: company.linkedin_page, status: :failed, failure_reason: "no_credits", **)
  end

  def queued = enqueued_jobs.map { [ _1["job_class"], _1["arguments"].first["_aj_globalid"] ] }

  it "looks up a profile refused with 402 for no credit once a test passes, and lands it" do
    apify_setting
    contact = person("Avery Blake")
    clear_enqueued_jobs
    pasted = ContactProfile.paste!(contact, "linkedin.com/in/fixture-1").profile
    stub_apify_failure(:no_credits)
    perform_enqueued_jobs

    expect(pasted.reload.display_state).to eq(:waiting_for_key)
    expect(ApifyKey.new.failure).to eq(:no_credits)

    WebMock.reset!
    stub_apify_key_test
    stub_apify_profile(apify_record("a-full-profile"))
    stub_profile_photo("https://example.com/fixture-9")
    perform_enqueued_jobs { ApifyKey.new.test! }

    expect(pasted.reload).to have_attributes(status: "found", name: "Avery Blake", failure_reason: nil)
    expect_apify_run_deleted
  end

  it "queues the Owner profile, then the lookups that waited, then the searches that waited" do
    waiting_search = searched(person("Blair Chen"))
    waiting_lookup = profile(person("Casey Diaz"), "fixture-2")
    owner = OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-3", slug: "fixture-3",
                                 status: :failed, failure_reason: "wrong_key")
    apify_setting
    clear_enqueued_jobs

    described_class.perform_now

    expect(queued).to eq([ [ "LookUpOwnerProfileJob", owner.to_global_id.to_s ],
                           [ "LookUpContactProfileJob", waiting_lookup.to_global_id.to_s ],
                           [ "SearchLinkedinJob", waiting_search.to_global_id.to_s ] ])
    expect([ owner, waiting_lookup ].map { _1.reload.status }).to eq(%w[looking_up looking_up])
    expect(waiting_search.reload.status).to eq("searching")
  end

  it "never searches for a Contact merged away, whose search stayed with them" do
    kept = person("Blair Chen")
    searched(kept)
    gone = person("Blair J. Chen")
    gone_search = searched(gone)
    HandMerge.new(kept, gone).merge!
    apify_setting
    clear_enqueued_jobs

    described_class.perform_now

    expect(queued).not_to include([ "SearchLinkedinJob", gone_search.to_global_id.to_s ])
  end

  it "leaves Not found and Couldn't reach LinkedIn alone" do
    not_found = profile(person("Avery Blake"), "fixture-1", status: :not_found, failure_reason: nil)
    unreachable = profile(person("Blair Chen"), "fixture-2", failure_reason: "couldnt_reach_linkedin")
    unreachable_search = searched(person("Casey Diaz"), failure_reason: "couldnt_reach_linkedin")
    apify_setting
    clear_enqueued_jobs

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
    expect([ not_found, unreachable, unreachable_search ].map { _1.reload.status }).to eq(%w[not_found failed failed])
  end

  it "catches up on nothing while the key is failing again" do
    waiting = profile(person("Avery Blake"), "fixture-1")
    apify_setting.update!(apify_key_failure: "no_credits")
    clear_enqueued_jobs

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
    expect(waiting.reload.display_state).to eq(:waiting_for_key)
  end

  describe "a first key" do
    it "searches everyone who would have been searched on their own once it passes, skipping closed Opportunities and past Interviews" do
      due = person("Avery Blake")
      scheduled = person("Blair Chen", interview: :scheduled, starts_at: 2.days.from_now)
      person("Casey Diaz", interview: :scheduled, starts_at: 2.days.ago)
      person("Drew Ellis", on: Opportunity.start!(stage: "rejected", company:))
      person("Emery", interview: :proposed)
      Contact.create!(name: "Finley Gray", employer: company)
      expect(LinkedinSearch.count).to eq(0)

      stub_apify_key_test
      apify_setting
      ApifyKey.new.test!

      expect(enqueued_jobs.map { _1["job_class"] }).to eq([ "ApifyKeyCatchUpJob" ])
      clear_enqueued_jobs
      described_class.perform_now

      expect(LinkedinSearch.pluck(:contact_id)).to contain_exactly(due.id, scheduled.id)
      expect(enqueued_jobs.map { _1["job_class"] }).to eq(%w[SearchLinkedinJob SearchLinkedinJob])
    end

    it "searches the hiring managers of open Opportunities too, skipping closed ones" do
      hiring_manager = Contact.create!(name: "Gale Harper", employer: company)
      Participant.create!(contact: hiring_manager, opportunity:, part: :hiring_manager)
      closed = Contact.create!(name: "Harley Irving", employer: company)
      Participant.create!(contact: closed, opportunity: Opportunity.start!(stage: "rejected", company:), part: :hiring_manager)
      recruiter = Contact.create!(name: "Indy Jones", employer: company)
      Participant.create!(contact: recruiter, opportunity:, part: :recruiter)
      expect(LinkedinSearch.count).to eq(0)

      stub_apify_key_test
      apify_setting
      ApifyKey.new.test!
      clear_enqueued_jobs
      described_class.perform_now

      expect(LinkedinSearch.pluck(:contact_id)).to contain_exactly(hiring_manager.id)
      expect(enqueued_jobs.map { _1["job_class"] }).to eq(%w[SearchLinkedinJob])
    end

    it "searches everyone taking part in an Opportunity at Interviewing, with no Interview ahead" do
      interviewing = Opportunity.start!(stage: "interviewing", company:)
      recruiter = Contact.create!(name: "Jamie Kerr", employer: company)
      Participant.create!(contact: recruiter, opportunity: interviewing, part: :recruiter)
      interviewed = person("Kai Lund", interview: :done, starts_at: 2.days.ago, on: interviewing)
      at_agency = Contact.create!(name: "Lee Moss", employer: Agency.create!(name: "Hays"))
      Participant.create!(contact: at_agency, opportunity: interviewing, part: :recruiter)
      expect(LinkedinSearch.count).to eq(0)

      stub_apify_key_test
      apify_setting
      ApifyKey.new.test!
      clear_enqueued_jobs
      described_class.perform_now

      expect(LinkedinSearch.pluck(:contact_id)).to contain_exactly(recruiter.id, interviewed.id)
    end

    it "searches once the key passes a later test, when its first test failed" do
      due = person("Avery Blake")
      stub_apify_key_test_refused
      apify_setting
      ApifyKey.new.test!
      perform_enqueued_jobs

      expect(LinkedinSearch.count).to eq(0)

      WebMock.reset!
      stub_apify_key_test
      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }

      expect(LinkedinSearch.pluck(:contact_id)).to eq([ due.id ])
    end

    it "searches once a corrected key passes, when the first key failed its test" do
      due = person("Avery Blake")
      stub_apify_key_test_refused
      apify_setting
      ApifyKey.new.test!

      WebMock.reset!
      stub_apify_key_test
      apify_setting(key: "apify_api_corrected")
      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }

      expect(LinkedinSearch.pluck(:contact_id)).to eq([ due.id ])
    end

    it "searches no one again when the key passes a second test, or is replaced" do
      person("Avery Blake")
      stub_apify_key_test
      apify_setting
      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }
      LinkedinSearch.delete_all

      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }
      apify_setting(key: "apify_api_replaced")
      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }

      expect(LinkedinSearch.count).to eq(0)
    end

    it "searches again when a key is added after one was removed" do
      stub_apify_key_test
      apify_setting
      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }
      Setting.current.update!(apify_api_key: nil)
      due = person("Avery Blake")
      expect(LinkedinSearch.count).to eq(0)

      apify_setting
      perform_enqueued_jobs(only: described_class) { ApifyKey.new.test! }

      expect(LinkedinSearch.pluck(:contact_id)).to eq([ due.id ])
    end

    it "runs the lookups and searches left under way when the last key was removed" do
      stub_apify_key_test
      apify_setting
      stuck = profile(person("Avery Blake"), "fixture-1", status: :looking_up, failure_reason: nil)
      stuck_search = LinkedinSearch.find_by!(contact: person("Blair Chen"))
      Setting.current.update!(apify_api_key: nil)
      clear_enqueued_jobs

      apify_setting
      ApifyKey.new.test!
      clear_enqueued_jobs
      described_class.perform_now

      expect(queued).to contain_exactly([ "LookUpContactProfileJob", stuck.to_global_id.to_s ],
                                        [ "SearchLinkedinJob", stuck_search.to_global_id.to_s ])
    end
  end

  it "queues no lookup or search with no key saved, and runs them once a new key passes" do
    stub_apify_key_test
    apify_setting
    kept = profile(person("Avery Blake"), "fixture-1", status: :found, failure_reason: nil)
    owner = OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-3", slug: "fixture-3", status: :found)
    contact = person("Blair Chen")
    Setting.current.update!(apify_api_key: nil)
    clear_enqueued_jobs

    [ kept, owner ].each(&:look_up_again!)
    search = LinkedinSearch.start!(contact)

    expect(enqueued_jobs).to be_empty

    apify_setting
    ApifyKey.new.test!
    clear_enqueued_jobs
    described_class.perform_now

    expect(queued).to contain_exactly([ "LookUpOwnerProfileJob", owner.to_global_id.to_s ],
                                      [ "LookUpContactProfileJob", kept.to_global_id.to_s ],
                                      [ "SearchLinkedinJob", search.to_global_id.to_s ])
  end

  it "catches up on nothing in the Demo" do
    profile(person("Avery Blake"), "fixture-1")
    apify_setting.update!(demo_loaded: true)
    clear_enqueued_jobs

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
  end
end
