require "rails_helper"

# Contact profiles spec, section 7, "When it's written": once the Contact profile and its web
# findings arrive, for every proposed or scheduled Interview the Contact is on, and when they are
# put on one later; again when the Contact profile or the Owner profile is looked up again. Done
# and cancelled Interviews keep theirs. Deleted by "Not them" (section 5). Driven through the real
# jobs, with Apify and Anthropic faked by WebMock (section 12).
RSpec.describe InterviewerBrief do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let!(:proposed) { Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ]) }
  let!(:scheduled) { Interview.create!(opportunity:, kind: :onsite, status: :scheduled, starts_at: 2.days.from_now, contacts: [ contact ]) }
  let!(:done) { Interview.create!(opportunity:, kind: :phone_screen, status: :done, starts_at: 2.weeks.ago, contacts: [ contact ]) }
  let!(:cancelled) { Interview.create!(opportunity:, kind: :other, status: :cancelled, contacts: [ contact ]) }
  let(:profile) { contact.profile }

  before do
    apify_setting
    llm_setting
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :looking_up)
    clear_enqueued_jobs
  end

  # Anthropic answers the web findings lookup and the brief, told apart by the schema each asks for.
  def stub_llm(brief: "anthropic_avery_blake_brief_without_owner_profile")
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do |request|
      findings = JSON.parse(request.body).to_json.include?("names_company")
      llm_answer("anthropic", recorded_answer(findings ? "anthropic_avery_blake_web_findings" : brief))
    end
  end

  def profile_arrives
    stub_apify_profile(apify_record("a-full-profile"))
    stub_profile_photo("https://example.com/fixture-9")
    stub_llm
    perform_enqueued_jobs { LookUpContactProfileJob.perform_later(profile) }
  end

  def brief_request = a_request(:post, LlmSpecHelpers::ANTHROPIC_URL).with { _1.body.include?("who_they_are") }

  it "is written once the Contact profile and its web findings arrive, for each proposed or scheduled Interview" do
    profile_arrives

    briefs = described_class.where(contact_profile: profile)
    expect(briefs.map(&:interview)).to contain_exactly(proposed, scheduled)
    expect(briefs).to all(be_written)
    expect(brief_request).to have_been_made.twice
    expect(brief_request.with { _1.body.include?("conf.example.com/2026/talks/dispatch-at-scale") }).to have_been_made.twice
  end

  it "is written without web findings while the LLM key can't search" do
    Setting.current.update!(anthropic_key_can_search: "no")

    profile_arrives

    expect(profile.reload).to be_web_findings_skipped
    expect(described_class.where(contact_profile: profile).map(&:interview)).to contain_exactly(proposed, scheduled)
  end

  it "is written when the Contact is put on a proposed or scheduled Interview later" do
    profile_arrives
    later = Interview.create!(opportunity:, kind: :onsite, status: :proposed)

    perform_enqueued_jobs { later.interview_contacts.create!(contact:) }

    expect(described_class.find_by(interview: later, contact_profile: profile)).to be_written
  end

  it "is not written for a Contact put on an Interview before their profile is in" do
    later = Interview.create!(opportunity:, kind: :onsite, status: :proposed)

    later.interview_contacts.create!(contact:)

    expect(described_class.count).to eq(0)
    expect(WriteInterviewerBriefJob).not_to have_been_enqueued
  end

  it "is rewritten after Look up again, while a done Interview keeps its brief as it was" do
    profile_arrives
    kept = described_class.create!(interview: done, contact_profile: profile, status: :written, model: "claude-sonnet-5-5",
                                   written_at: 2.weeks.ago, content: { "who_they_are" => [ "As it was." ] })
    written_at = described_class.find_by(interview: proposed).written_at
    WebMock::RequestRegistry.instance.reset!

    travel(1.hour) { perform_enqueued_jobs { profile.look_up_again! } }

    expect(described_class.find_by(interview: proposed).written_at).to be > written_at
    expect(brief_request).to have_been_made.twice
    expect(kept.reload).to have_attributes(who_they_are: [ "As it was." ], written_at: kept.written_at)
  end

  it "is rewritten on open Interviews when the Owner profile is looked up again" do
    profile_arrives
    owner = OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found,
                                 raw: apify_record("c-full-profile-hidden-last-name"))
    WebMock::RequestRegistry.instance.reset!
    stub_llm(brief: "anthropic_avery_blake_brief")

    perform_enqueued_jobs { owner.look_up_again! }

    expect(described_class.where(contact_profile: profile)).to all(have_attributes(common_ground: be_present))
    expect(brief_request).to have_been_made.twice
  end

  it "waits for the Contact's web findings when the Owner profile arrives meanwhile, so it is written once" do
    profile.update!(status: :found, raw: apify_record("a-full-profile"), web_findings_status: :looking_up)
    brief = described_class.create!(interview: proposed, contact_profile: profile, status: :written,
                                    content: { "who_they_are" => [ "As it was." ] })
    owner = OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found,
                                 raw: apify_record("c-full-profile-hidden-last-name"))

    owner.arrived
    expect(WriteInterviewerBriefJob).not_to have_been_enqueued

    profile.update!(web_findings_status: :found)
    LookUpWebFindingsJob.write_briefs_after(profile)
    expect(WriteInterviewerBriefJob).to have_been_enqueued.once.with(brief)
  end

  it "is rewritten on open Interviews without common ground when the Owner profile is cleared" do
    OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found,
                         raw: apify_record("c-full-profile-hidden-last-name"))
    profile_arrives
    kept = described_class.create!(interview: done, contact_profile: profile, status: :written, written_at: 2.weeks.ago,
                                   content: { "who_they_are" => [ "As it was." ], "common_ground" => [] })
    stub_llm

    perform_enqueued_jobs { OwnerProfile.clear! }

    expect(described_class.where(interview: [ proposed, scheduled ])).to all(be_without_owner_profile)
    expect(kept.reload).to have_attributes(common_ground: [], written_at: kept.written_at)
  end

  it "is deleted by Not them, on done and cancelled Interviews too" do
    profile_arrives
    described_class.create!(interview: done, contact_profile: profile, status: :written)
    described_class.create!(interview: cancelled, contact_profile: profile, status: :written)

    profile.not_them!

    expect(described_class.count).to eq(0)
  end

  it "is deleted on open Interviews when another LinkedIn URL is pasted, while done and cancelled ones keep theirs" do
    profile_arrives
    kept = [ done, cancelled ].map { described_class.create!(interview: _1, contact_profile: profile, status: :written) }
    profile.reload.update!(status: :not_found)

    ContactProfile.paste!(contact, "https://www.linkedin.com/in/fixture-2")

    expect(described_class.all).to match_array(kept)
  end

  it "is kept when the same LinkedIn URL is pasted again" do
    profile_arrives

    ContactProfile.paste!(contact, profile.linkedin_url)

    expect(described_class.where(contact_profile: profile).map(&:interview)).to contain_exactly(proposed, scheduled)
  end

  it "is never written in the Demo" do
    profile.update!(status: :found, raw: apify_record("a-full-profile"), web_findings_status: :found, web_findings: [])
    Setting.current.update!(demo_loaded: true)

    perform_enqueued_jobs { InterviewerBriefs.write_later(profile) }

    expect(described_class.count).to eq(0)
    expect(WebMock).not_to have_requested(:any, //)
  end
end
