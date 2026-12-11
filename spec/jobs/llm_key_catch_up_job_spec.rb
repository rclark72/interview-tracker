require "rails_helper"

RSpec.describe LlmKeyCatchUpJob do
  include ActiveJob::TestHelper

  def test_result(outcome) = LlmKeyTest::Result.new(provider: "anthropic", outcome:)

  def queued(job_class) = enqueued_jobs.select { _1["job_class"] == job_class.name }

  def looked_up = queued(LookUpCompanyProfileJob).map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]) }

  # A Company whose profile ended as status, made before any key was saved so nothing is queued.
  def company_with_profile(name, status, **attributes)
    Company.create!(name:).tap { _1.create_profile!(status:, **attributes) }
  end

  it "extracts the Emails that waited and retries the lookups that failed because of the key, and nothing else" do
    refused = company_with_profile("Refused", :failed, key_failure: "no_credits", failure_reason: "The lookup was refused")
    company_with_profile("Unknown", :not_found, failure_reason: "Nothing reliable was found about Unknown.")
    company_with_profile("Flaky", :failed, failure_reason: "The lookup failed 3 times.")
    Company.create!(name: "No profile")
    llm_setting

    described_class.perform_now

    expect(queued(ExtractUnprocessedEmailsJob).size).to eq(1)
    expect(looked_up).to contain_exactly(refused)
    expect(refused.profile.reload).to be_looking_up
    expect(CompanyProfile.not_found.count).to eq(1)
  end

  it "looks up every Company without a profile once the key in use can search, the skipped ones too" do
    refused = company_with_profile("Refused", :failed, key_failure: "wrong_key")
    skipped = company_with_profile("Skipped", :skipped, failure_reason: "Company profile needs billing on your Gemini key.")
    company_with_profile("Unknown", :not_found)
    company_with_profile("Found", :found, summary: "Ships freight.")
    missing = Company.create!(name: "No profile")
    LlmKey.in_use(llm_setting).tested!(test_result(:works))
    clear_enqueued_jobs

    described_class.perform_now

    expect(looked_up).to contain_exactly(refused, skipped, missing)
    expect(missing.reload.profile).to be_looking_up
  end

  it "never looks up a Company merged away, whose Company profile stays as it was for Undo" do
    kept = company_with_profile("Northwind", :found, summary: "Ships freight.")
    gone = company_with_profile("Northwind Freight", :failed, key_failure: "wrong_key")
    merged_by_name = Company.create!(name: "Northwind Logistics")
    HandMerge.new(kept, gone).merge!
    HandMerge.new(kept, merged_by_name).merge!
    LlmKey.in_use(llm_setting).tested!(test_result(:works))
    clear_enqueued_jobs

    described_class.perform_now

    expect(looked_up).to be_empty
  end

  describe "web findings about Contacts (contact profiles spec, section 6)" do
    def found_profile(slug, web_findings_status)
      contact = Contact.create!(name: slug, employer: Company.create!(name: "#{slug} Inc").tap { _1.create_profile!(status: :found) })
      contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :found, web_findings_status:)
    end

    def findings_looked_up = queued(LookUpWebFindingsJob).map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]) }

    it "looks up the findings that waited for the key, and once it can search the skipped ones too" do
      waiting = found_profile("fixture-1", :waiting_for_key)
      skipped = found_profile("fixture-2", :skipped)
      found_profile("fixture-3", :found)
      found_profile("fixture-4", :failed)
      llm_setting

      described_class.perform_now
      expect(findings_looked_up).to contain_exactly(waiting)
      expect(waiting.reload).to be_web_findings_looking_up

      clear_enqueued_jobs
      LlmKey.in_use.tested!(test_result(:works))
      clear_enqueued_jobs
      described_class.perform_now
      expect(findings_looked_up).to contain_exactly(skipped)
    end
  end

  describe "Interviewer briefs (contact profiles spec, section 7)" do
    def brief(slug, status, web_findings_status: :found, interview_status: :proposed, content: nil)
      contact = Contact.create!(name: slug, employer: Company.create!(name: "#{slug} Inc").tap { _1.create_profile!(status: :found) })
      profile = contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :found,
                                        raw: apify_record("a-full-profile"), web_findings_status:)
      interview = Interview.create!(opportunity: Opportunity.start!(stage: "interviewing", company: contact.employer),
                                    kind: :technical, status: interview_status, starts_at: (2.days.ago if interview_status == :done))
      InterviewerBrief.create!(interview:, contact_profile: profile, status:, content:)
    end

    def briefs_written = queued(WriteInterviewerBriefJob).map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]) }

    it "writes the briefs that waited for the key, leaving those whose web findings are looked up first to follow them" do
      waiting = brief("fixture-1", :waiting_for_key)
      brief("fixture-2", :failed)
      brief("fixture-3", :written)
      after_findings = brief("fixture-4", :waiting_for_key, web_findings_status: :waiting_for_key)
      llm_setting

      described_class.perform_now

      expect(briefs_written).to contain_exactly(waiting)
      expect(waiting.reload).to be_writing
      expect(queued(LookUpWebFindingsJob).size).to eq(1)
      expect(after_findings.reload).to be_waiting_for_key
    end

    it "deletes a brief that waited on an Interview since done or cancelled and was never written, and leaves one written before as it was" do
      unwritten_done = brief("fixture-1", :waiting_for_key, interview_status: :done)
      unwritten_cancelled = brief("fixture-2", :waiting_for_key, interview_status: :cancelled)
      written_before = brief("fixture-3", :waiting_for_key, interview_status: :done, content: { "who_they_are" => [ "As it was." ] })
      llm_setting

      described_class.perform_now

      expect(briefs_written).to be_empty
      expect(InterviewerBrief.where(id: [ unwritten_done, unwritten_cancelled ])).to be_empty
      expect(written_before.reload).to have_attributes(status: "written", who_they_are: [ "As it was." ])
    end
  end

  it "does nothing when the key in use is failing again by the time it runs, as when a new key's test finds no credits" do
    company_with_profile("Refused", :failed, key_failure: "no_credits")
    Company.create!(name: "No profile")
    LlmKey.in_use(llm_setting).tested!(test_result(:works))
    LlmKey.new(Setting.current, "anthropic").failing!(:no_credits)
    clear_enqueued_jobs

    described_class.perform_now

    expect(enqueued_jobs).to be_empty
  end
end
