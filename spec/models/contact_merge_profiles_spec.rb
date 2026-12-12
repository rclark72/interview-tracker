require "rails_helper"

# Contact profiles spec, section 8, "Contact merges and Interview folds": what a Contact merge does
# to the two sides' Contact profiles, rejected URLs, Possible matches, searches and Interviewer
# briefs.
RSpec.describe "Contact merges with Contact profiles" do
  include ActiveJob::TestHelper

  let(:company) { company_on_linkedin("Northwind Freight", "fixture-company-1") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let!(:kept) { Contact.create!(name: "Avery Blake", employer: company) }
  # A different full name, or the two would merge automatically as they are made (AutomaticContactMerge).
  let!(:other) { Contact.create!(name: "Avery J. Blake", employer: company) }

  before do
    apify_setting
    llm_setting
  end

  def company_on_linkedin(name, page)
    Company.create!(name:).tap do
      (_1.reload.profile || _1.build_profile).update!(status: :found, linkedin_url: "https://www.linkedin.com/company/#{page}/")
    end
  end

  def profile_for(contact, slug)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :found,
                            raw: apify_record("a-full-profile"), web_findings_status: :found)
  end

  def url(slug) = "https://www.linkedin.com/in/#{slug}"

  def interview(status, *contacts)
    Interview.create!(opportunity:, kind: :technical, status:, starts_at: (status == :proposed ? nil : 1.day.ago), contacts:)
  end

  def brief(interview, profile)
    InterviewerBrief.find_or_initialize_by(interview:, contact_profile: profile)
                    .tap { _1.update!(status: :written, content: { "who_they_are" => [ "Them" ] }) }
  end

  describe "the merge picker" do
    it "asks which is theirs when both have a different confirmed Contact profile, and nothing else" do
      profile_for(kept, "fixture-1")
      profile_for(other, "fixture-2")
      other.update!(name: "Avery Q. Blake")

      merge = HandMerge.new(kept, other)

      expect(merge.profiles_to_pick).to eq([ kept.profile, other.profile ])
      expect(merge.differences.map(&:field)).to eq([ "name" ])
    end

    it "asks nothing when only one is confirmed, beside one LinkedIn has no profile at" do
      kept.create_profile!(linkedin_url: url("fixture-1"), slug: "fixture-1", status: :not_found)
      profile_for(other, "fixture-2")

      expect(HandMerge.new(kept, other).profiles_to_pick).to be_empty
    end

    it "asks nothing when only one has a Contact profile, or the owner settled one" do
      other_profile = profile_for(other, "fixture-2")
      expect(HandMerge.new(kept, other).profiles_to_pick).to be_empty

      profile_for(kept, "fixture-1")
      expect(HandMerge.new(kept, other, settled_profile: other_profile).profiles_to_pick).to be_empty
    end
  end

  describe "the Contact profile kept" do
    it "keeps the kept side's by default, deletes the other's and remembers its URL as Not them" do
      profile_for(kept, "fixture-1")
      other_profile = profile_for(other, "fixture-2")

      HandMerge.new(kept, other).merge!

      expect(kept.reload.profile.linkedin_url).to eq(url("fixture-1"))
      expect(ContactProfile.exists?(other_profile.id)).to be(false)
      expect(kept.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ url("fixture-2") ])
    end

    it "keeps the other side's when the owner settles it, and remembers the kept side's as Not them" do
      kept_profile = profile_for(kept, "fixture-1")
      other_profile = profile_for(other, "fixture-2")

      HandMerge.new(kept, other, settled_profile: other_profile).merge!

      expect(kept.reload.profile).to eq(other_profile)
      expect(ContactProfile.exists?(kept_profile.id)).to be(false)
      expect(kept.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ url("fixture-1") ])
    end

    it "keeps the only one there is, whichever side has it" do
      other_profile = profile_for(other, "fixture-2")

      HandMerge.new(kept, other).merge!

      expect(kept.reload.profile).to eq(other_profile)
      expect(kept.rejected_linkedin_urls).to be_empty
    end

    it "keeps the confirmed one over one LinkedIn has no profile at, which it remembers as Not them" do
      kept_profile = kept.create_profile!(linkedin_url: url("fixture-1"), slug: "fixture-1", status: :not_found)
      other_profile = profile_for(other, "fixture-2")

      HandMerge.new(kept, other).merge!

      expect(kept.reload.profile).to eq(other_profile)
      expect(ContactProfile.exists?(kept_profile.id)).to be(false)
      expect(kept.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ url("fixture-1") ])
    end

    it "keeps a settled profile when the other side's is the one LinkedIn has no profile at" do
      kept.create_profile!(linkedin_url: url("fixture-1"), slug: "fixture-1", status: :not_found)
      other_profile = profile_for(other, "fixture-2")

      HandMerge.new(kept, other, settled_profile: other_profile).merge!

      expect(kept.reload.profile).to eq(other_profile)
    end
  end

  describe "Possible matches and the search" do
    def with_matches(contact, *slugs)
      LinkedinSearch.find_or_initialize_by(contact:).update!(status: :found, first_name: "Avery", last_name: "Blake",
                                                             company_linkedin_url: company.linkedin_page)
      slugs.each { contact.possible_matches.create!(linkedin_url: url(_1), slug: _1) }
    end

    it "combines both sides' rejected URLs" do
      kept.rejected_linkedin_urls.create!(linkedin_url: url("fixture-7"))
      other.rejected_linkedin_urls.create!(linkedin_url: url("fixture-8"))

      HandMerge.new(kept, other).merge!

      expect(kept.reload.rejected_linkedin_urls.pluck(:linkedin_url)).to contain_exactly(url("fixture-7"), url("fixture-8"))
    end

    it "drops the Possible matches and the search once the merged Contact has a Contact profile" do
      with_matches(kept, "fixture-3")
      profile_for(other, "fixture-2")

      HandMerge.new(kept, other).merge!

      expect(kept.reload.possible_matches).to be_empty
      expect(kept.linkedin_search).to be_nil
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "combines both sides' Possible matches when the profile kept is one LinkedIn has no profile at" do
      with_matches(kept, "fixture-3")
      with_matches(other, "fixture-4")
      kept.create_profile!(linkedin_url: url("fixture-1"), slug: "fixture-1", status: :not_found)

      HandMerge.new(kept, other).merge!

      expect(kept.reload.possible_matches.pluck(:slug)).to contain_exactly("fixture-3", "fixture-4")
      expect(kept.linkedin_search).to be_found
    end

    it "combines both sides' Possible matches without a Contact profile, minus the rejected" do
      with_matches(kept, "fixture-3", "fixture-4")
      with_matches(other, "fixture-4", "fixture-5", "fixture-6")
      other.rejected_linkedin_urls.create!(linkedin_url: url("fixture-3"))

      HandMerge.new(kept, other).merge!

      expect(kept.reload.possible_matches.pluck(:slug)).to contain_exactly("fixture-4", "fixture-5", "fixture-6")
      expect(kept.linkedin_search).to be_found
      expect(SearchLinkedinJob).not_to have_been_enqueued
    end

    it "searches again when the other's name, a Suggested change from the Merge, is used" do
      other.update!(name: "Avery Q. Blake")
      interview(:proposed, kept)
      with_matches(kept, "fixture-3")
      clear_enqueued_jobs
      merge = HandMerge.new(kept, other).merge!
      expect(SearchLinkedinJob).not_to have_been_enqueued

      merge.suggested_changes.find_by!(field_name: "name").use!

      expect(kept.reload.possible_matches).to be_empty
      expect(kept.linkedin_search).to have_attributes(status: "searching", first_name: "Avery Q.")
      expect(SearchLinkedinJob).to have_been_enqueued.once
    end

    it "searches again when the Merge takes the other's Company where the kept side had none" do
      elsewhere = company_on_linkedin("Fabrikam", "fixture-company-2")
      other.update!(employer: elsewhere)
      kept.update!(employer: nil)
      interview(:proposed, kept)
      with_matches(kept, "fixture-3")
      clear_enqueued_jobs

      HandMerge.new(kept, other).merge!

      expect(kept.reload.possible_matches).to be_empty
      expect(kept.linkedin_search).to have_attributes(status: "searching", company_linkedin_url: elsewhere.linkedin_page)
      expect(SearchLinkedinJob).to have_been_enqueued.once
    end
  end

  describe "Interviewer briefs" do
    let(:kept_profile) { profile_for(kept, "fixture-1") }
    let(:other_profile) { profile_for(other, "fixture-2") }
    let!(:both_on) { interview(:proposed, kept, other) }
    let!(:kept_done) { interview(:done, kept) }
    let!(:other_scheduled) { interview(:scheduled, other) }
    let!(:other_cancelled) { interview(:cancelled, other) }

    before do
      brief(both_on, kept_profile)
      brief(kept_done, kept_profile)
      brief(both_on, other_profile)
      brief(other_scheduled, other_profile)
      brief(other_cancelled, other_profile)
      clear_enqueued_jobs
    end

    it "deletes those from the profile not picked everywhere, and writes the kept one's afresh on each proposed or scheduled Interview" do
      HandMerge.new(kept, other).merge!

      expect(InterviewerBrief.where(contact_profile_id: other_profile.id)).to be_empty
      briefs = kept_profile.briefs.reload.index_by(&:interview)
      expect(briefs.keys).to contain_exactly(both_on, kept_done, other_scheduled)
      expect(briefs.values_at(both_on, other_scheduled)).to all(be_writing)
      expect(briefs[kept_done]).to be_written
      expect(WriteInterviewerBriefJob).to have_been_enqueued.twice
    end

    it "keeps only the picked profile's brief where both were on one Interview" do
      HandMerge.new(kept, other, settled_profile: other_profile).merge!

      expect(InterviewerBrief.where(contact_profile_id: kept_profile.id)).to be_empty
      expect(both_on.interviewer_briefs.reload.map(&:contact_profile)).to eq([ other_profile ])
      expect(other_profile.briefs.reload.map(&:interview)).to contain_exactly(both_on, other_scheduled, other_cancelled)
      expect(WriteInterviewerBriefJob).to have_been_enqueued.twice
    end
  end
end
