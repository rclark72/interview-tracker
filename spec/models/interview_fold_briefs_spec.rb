require "rails_helper"

# Contact profiles spec, section 8, "Interview folds": a fold keeps the kept Interview's
# Interviewer brief for each Contact and takes the other's only for Contacts it lacked. When a fold
# or an Automatic merge is undone, the Interview that splits off gets a fresh brief if it is still
# proposed or scheduled.
RSpec.describe "Interviewer briefs through Interview folds" do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Pinecrest Rentals") }
  let(:opportunity) { Opportunity.start!(stage: "screening", company:) }
  let(:pat) { Contact.create!(name: "Pat Morrow", employer: company) }
  let(:sam) { Contact.create!(name: "Sam Hiring", employer: company) }
  let!(:pat_profile) { profile_for(pat, "fixture-1") }
  let!(:sam_profile) { profile_for(sam, "fixture-2") }

  before { llm_setting }

  def profile_for(contact, slug)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :found,
                            raw: apify_record("a-full-profile"), web_findings_status: :found)
  end

  # The Contacts whose briefs were queued, one entry per brief queued. A fold, an undone fold and an
  # undone Automatic merge each queue at most one brief per Contact: the InterviewContact callback
  # that puts a Contact on an Interview finds the briefs already moved (InterviewDuplicates#fold!).
  def contacts_queued
    enqueued_jobs.select { _1["job_class"] == "WriteInterviewerBriefJob" }
                 .map { GlobalID::Locator.locate(_1["arguments"].first["_aj_globalid"]).contact_profile.contact }
  end

  def brief(interview, profile)
    InterviewerBrief.find_or_initialize_by(interview:, contact_profile: profile)
                    .tap { _1.update!(status: :written, content: { "who_they_are" => [ interview.kind ] }) }
  end

  describe "a fold" do
    let!(:screen) do
      opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: 3.days.from_now, contacts: [ pat ])
    end
    let!(:reschedule) { opportunity.interviews.create!(kind: :phone_screen, status: :proposed, contacts: [ pat, sam ]) }
    let!(:screen_brief) { brief(screen, pat_profile) }
    let!(:sam_brief) { brief(reschedule, sam_profile) }

    before do
      brief(reschedule, pat_profile)
      clear_enqueued_jobs
    end

    it "keeps the kept Interview's brief for each Contact and takes the other's only for Contacts it lacked" do
      InterviewDuplicates.collapse!(opportunity)

      expect(screen.interviewer_briefs.reload).to contain_exactly(screen_brief, sam_brief)
      expect(sam_brief.reload).to be_written
      expect(screen_brief.reload.content).to eq("who_they_are" => [ "phone_screen" ])
      expect(WriteInterviewerBriefJob).not_to have_been_enqueued
    end

    it "writes again a brief it takes that had failed" do
      sam_brief.update!(status: :failed)

      InterviewDuplicates.collapse!(opportunity)

      expect(sam_brief.reload).to have_attributes(interview: screen, status: "writing")
      expect(WriteInterviewerBriefJob).to have_been_enqueued.once.with(sam_brief)
    end

    it "queues at most one brief per Contact, folded and undone, even when every brief had failed" do
      InterviewerBrief.update_all(status: "failed")

      InterviewDuplicates.collapse!(opportunity)
      expect(contacts_queued.tally.values).to all(eq(1))

      clear_enqueued_jobs
      Flag.folded.sole.undo!
      expect(contacts_queued).to contain_exactly(pat, sam)
    end

    it "gives the Interview that splits off fresh briefs when the fold is undone, while it is proposed" do
      InterviewDuplicates.collapse!(opportunity)
      clear_enqueued_jobs

      Flag.folded.sole.undo!

      back = Interview.find(reschedule.id)
      expect(back.interviewer_briefs.map(&:contact_profile)).to contain_exactly(pat_profile, sam_profile)
      expect(back.interviewer_briefs).to all(be_writing)
      expect(screen.interviewer_briefs.reload).to eq([ screen_brief ])
      expect(screen_brief.reload).to be_written
      expect(WriteInterviewerBriefJob).to have_been_enqueued.twice
    end
  end

  describe "an Automatic merge undone" do
    let(:title) { "Senior Software Engineer" }
    let(:screen_at) { 3.days.from_now.change(usec: 0) }
    let(:intro_at) { 2.days.ago.change(usec: 0) }
    let!(:kept) do
      Opportunity.start!(stage: "screening", company:, role_title: title).tap do
        _1.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: screen_at, contacts: [ pat ])
        _1.interviews.create!(kind: :phone_screen, status: :done, starts_at: intro_at, contacts: [ pat ])
      end
    end
    let!(:other) { Opportunity.start!(stage: "applied", company:, role_title: title) }
    let!(:screen_copy) { other.interviews.create!(kind: :other, status: :scheduled, starts_at: screen_at, contacts: [ pat, sam ]) }
    let!(:intro_copy) { other.interviews.create!(kind: :other, status: :done, starts_at: intro_at, contacts: [ sam ]) }

    before do
      brief(screen_copy, sam_profile)
      brief(intro_copy, sam_profile)
      AutomaticMerge.merge_if_sure!(other, kept, revealed: false)
      clear_enqueued_jobs
    end

    it "gives an Interview that splits off a fresh brief only if it is still proposed or scheduled, and a done one its own back" do
      Flag.sole.undo!

      restored = other.reload.interviews.index_by(&:status)
      expect(restored.keys).to contain_exactly("scheduled", "done")
      expect(restored["scheduled"].interviewer_briefs.map { [ _1.contact_profile, _1.status ] })
        .to contain_exactly([ pat_profile, "writing" ], [ sam_profile, "writing" ])
      expect(restored["done"]).to eq(intro_copy)
      expect(restored["done"].interviewer_briefs.map { [ _1.contact_profile, _1.status ] }).to eq([ [ sam_profile, "written" ] ])
      expect(WriteInterviewerBriefJob).to have_been_enqueued.twice
    end

    it "queues at most one brief per Contact when undone" do
      Flag.sole.undo!

      expect(contacts_queued).to contain_exactly(pat, sam)
    end
  end
end
