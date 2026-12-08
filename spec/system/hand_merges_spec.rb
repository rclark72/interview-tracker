require "rails_helper"

RSpec.describe "Hand merges", type: :system do
  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:harbor) { Agency.create!(name: "Harborline Talent") }
  let(:email) { Email.create!(email_attributes(subject: "Platform role at Northwind")) }

  let!(:platform) do
    Opportunity.start!(stage: "applied", company: northwind, role_title: "Platform Lead",
                       role_location: "Berlin")
  end
  let!(:duplicate) do
    Opportunity.start!(stage: "screening", company: northwind, agency: harbor,
                       role_title: "Platform Engineering Lead", role_location: "Berlin",
                       role_compensation: "€120k").tap do |opportunity|
      OpportunityEmail.create!(opportunity:, email:)
      opportunity.interviews.create!(kind: :phone_screen, status: :proposed)
    end
  end

  def card(title)
    find(".card", text: title)
  end

  # The picker: one group per differing field, a radio for each side's value.
  def picker_field(label)
    find("fieldset", text: /\A#{label}/)
  end

  def expect_picker_for(fields)
    expect(page).to have_css("h1", text: "Merge")
    expect(all("fieldset legend").map(&:text)).to eq(fields)
  end

  it "merges from a Merge suggestion, listing only the fields that differ" do
    MergeSuggestion.suggest!(platform, duplicate, reason: :similar_role)

    visit root_path(review: "open")
    within("#review-list") { click_link "Merge…" }

    expect_picker_for([ "Stage", "Agency", "Title", "Compensation" ])
    within(picker_field("Stage")) do
      expect(page).to have_checked_field("Screening").and have_unchecked_field("Applied")
    end
    within(picker_field("Agency")) { expect(page).to have_checked_field("Harborline Talent") }
    within(picker_field("Title")) { choose "Platform Engineering Lead" }
    click_button "Merge"

    expect(page).to have_css("h1", text: "Northwind Freight")
    expect(page).to have_text("Merged.")
    expect(page).to have_css("details.conv:has(li#email_#{email.id})", text: "Platform role at Northwind")
    expect(platform.reload).to have_attributes(role_title: "Platform Engineering Lead", stage: "screening",
                                               agency: harbor, role_compensation: "€120k")
    expect(platform.interviews.size).to eq(1)
    expect(duplicate.reload.merged_into).to eq(platform)
    expect(MergeSuggestion.last).to be_merged

    visit root_path
    expect(page).to have_link("Review list 0")
    expect(page).to have_css(".card", count: 1)
  end

  it "merges with another Opportunity picked from its page" do
    visit opportunity_path(platform)
    click_link "Merge with…"
    click_link "Northwind Freight · Platform Engineering Lead"

    expect_picker_for([ "Stage", "Agency", "Title", "Compensation" ])
    within(picker_field("Stage")) { choose "Screening" }
    click_button "Merge"

    expect(page).to have_text("Merged.")
    expect(platform.reload).to have_attributes(stage: "screening", role_title: "Platform Lead")
  end

  it "starts a merge when one card is dragged onto another" do
    visit root_path
    card("Platform Engineering Lead").drag_to(card("Platform Lead"))

    expect_picker_for([ "Stage", "Agency", "Title", "Compensation" ])
    click_button "Merge"

    expect(page).to have_text("Merged.")
    expect(duplicate.reload.merged_into).to eq(platform)
  end

  it "sends a merged-away Opportunity's page on to the one it went into" do
    HandMerge.new(platform, duplicate).merge!

    visit opportunity_path(duplicate)

    expect(page).to have_current_path(opportunity_path(platform))
  end

  it "merges two Companies from the Company panel" do
    freight = Company.create!(name: "Northwind Freight GmbH", notes: "The German arm")
    other = Opportunity.start!(stage: "applied", company: freight, role_title: "Data Engineer")

    visit opportunity_path(platform)
    within(".company") { click_link "Merge with another Company…" }
    click_link "Northwind Freight GmbH"

    expect_picker_for([ "Name", "Notes" ])
    within(picker_field("Notes")) { expect(page).to have_checked_field("The German arm") }
    click_button "Merge"

    expect(page).to have_css("h1", text: "Northwind Freight")
    expect(page).to have_text("Merged.")
    expect(other.reload.company).to eq(northwind)
    expect(northwind.reload.notes).to eq("The German arm")
    expect(Company.exists?(freight.id)).to be(false)
  end

  it "merges two Contacts from the People list" do
    jo = Contact.new(name: "Jo Park").tap { _1.add_address("jo@northwind.example") }.tap(&:save!)
    joanna = Contact.new(name: "Joanna Park").tap { _1.add_address("joanna@mail.example") }.tap(&:save!)
    platform.participants.create!(contact: jo, part: :recruiter)
    duplicate.participants.create!(contact: joanna, part: :hiring_manager)

    visit opportunity_path(platform)
    within(".company li", text: "Jo Park") { click_link "Merge…" }
    click_link "Joanna Park"

    expect_picker_for([ "Name" ])
    within(picker_field("Name")) { choose "Joanna Park" }
    click_button "Merge"

    expect(page).to have_text("Merged.")
    within(".company") { expect(page).to have_text("Joanna Park") }
    expect(jo.reload.addresses.map(&:address)).to contain_exactly("jo@northwind.example", "joanna@mail.example")
    expect(jo.participants.map(&:part)).to contain_exactly("recruiter", "hiring_manager")
  end
end
