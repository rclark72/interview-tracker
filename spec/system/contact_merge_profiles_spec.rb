require "rails_helper"

# Contact profiles spec, section 8, two journeys from This is them on a LinkedIn profile that is
# already another Contact's: one merges the two automatically with that profile settled, then
# undoes the Merge from its Flag; for two called not the same, the other goes through "Merge them?"
# and the merge picker with that profile settled. The exact text is checked in
# spec/requests/contact_merge_profiles_spec.rb and spec/requests/automatic_contact_merges_spec.rb.
RSpec.describe "Merging two Contacts who share a LinkedIn profile", type: :system do
  include ActiveJob::TestHelper

  it "merges the two on This is them, keeps the shared profile and writes its brief, then splits them on Undo" do
    apify_setting
    llm_setting
    company = Company.create!(name: "Northwind Freight")
    opportunity = Opportunity.start!(stage: "interviewing", company:)
    avery = Contact.create!(name: "Avery Blake", employer: company)
    xu = Contact.create!(name: "Avery Xu", employer: company)
    Participant.create!(contact: xu, opportunity:, part: :hiring_manager)
    interview = Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ avery ])
    avery.create_linkedin_search!(status: :found, first_name: "Avery", last_name: "Blake")
    avery.possible_matches.create!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", name: "Avery Blake")
    avery.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-9", slug: "fixture-9", status: :not_found)
    xu_profile = xu.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                                    web_findings_status: :found, raw: apify_record("a-full-profile"),
                                    name: "Avery Blake", headline: "Invented headline 1")
    clear_enqueued_jobs

    visit opportunity_path(opportunity)
    within(".ir-person") { click_button "This is them" }

    expect(page).to have_text("they have the same LinkedIn profile")
    within(".ir-person") { expect(page).to have_css(".ir-slot", text: "Invented headline 1").and have_no_css(".pm-list") }
    expect(xu.reload.merged_into).to eq(avery)
    expect(avery.reload.profile).to eq(xu_profile)
    expect(avery.possible_matches).to be_empty
    expect(avery.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ "https://www.linkedin.com/in/fixture-9" ])
    expect(avery.participants.map(&:part)).to eq([ "hiring_manager" ])
    expect(InterviewerBrief.find_by(interview:, contact_profile: xu_profile)).to be_writing
    expect(WriteInterviewerBriefJob).to have_been_enqueued.once
    expect(LookUpContactProfileJob).not_to have_been_enqueued

    visit root_path(review: "open")
    within(".ri", text: "who was the same Contact") { click_button "Undo" }

    expect(page).to have_text("Undone.")
    expect(xu.reload.merged_into).to be_nil
    expect(xu.profile).to eq(xu_profile)
    expect(xu.participants.map(&:part)).to eq([ "hiring_manager" ])
    expect(avery.reload.profile).to be_nil
    expect(avery.interviews).to eq([ interview ])
    expect(Flag.sole).to be_undone
  end

  it "asks \"Merge them?\" of two called not the same, leaves the Possible matches on Not now, then merges with the profile settled" do
    apify_setting
    llm_setting
    company = Company.create!(name: "Northwind Freight")
    opportunity = Opportunity.start!(stage: "interviewing", company:)
    avery = Contact.create!(name: "Avery Blake", employer: company)
    xu = Contact.create!(name: "Avery Xu", employer: company)
    MergeSuggestion.suggest!(avery, xu, reason: :same_first_name).not_the_same!
    Participant.create!(contact: xu, opportunity:, part: :hiring_manager)
    interview = Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ avery ])
    avery.create_linkedin_search!(status: :found, first_name: "Avery", last_name: "Blake")
    avery.possible_matches.create!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", name: "Avery Blake")
    avery.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-9", slug: "fixture-9", status: :not_found)
    xu_profile = xu.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                                    web_findings_status: :found, raw: apify_record("a-full-profile"),
                                    name: "Avery Blake", headline: "Invented headline 1")
    clear_enqueued_jobs

    visit opportunity_path(opportunity)
    within(".ir-person") { click_button "This is them" }
    within(".ir-person") do
      expect(page).to have_css(".lp-merge")
      click_button "Not now"
    end
    within(".ir-person") { expect(page).to have_no_css(".lp-merge").and have_css(".pm-list li", count: 1) }
    expect(xu.reload.merged_into).to be_nil
    expect(avery.reload.profile.slug).to eq("fixture-9")
    expect(LookUpContactProfileJob).not_to have_been_enqueued

    within(".ir-person") { click_button "This is them" }
    within(".ir-person .lp-merge") { click_link "Merge them" }
    within("dialog.mg-dialog[open]") do
      expect(page).to have_css(".mg-stage", text: "fixture-1").and have_no_field("profile_id", type: "radio")
      click_button "Merge"
    end

    expect(page).to have_no_css("dialog.mg-dialog[open]")
    within(".ir-person") { expect(page).to have_css(".ir-slot", text: "Invented headline 1").and have_no_css(".pm-list") }
    expect(xu.reload.merged_into).to eq(avery)
    expect(Merge.sole).not_to be_automatic
    expect(avery.reload.profile).to eq(xu_profile)
    expect(avery.possible_matches).to be_empty
    expect(avery.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ "https://www.linkedin.com/in/fixture-9" ])
    expect(InterviewerBrief.find_by(interview:, contact_profile: xu_profile)).to be_writing
    expect(WriteInterviewerBriefJob).to have_been_enqueued.once
  end
end
