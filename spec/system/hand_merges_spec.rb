require "rails_helper"

RSpec.describe "Hand merges", type: :system do
  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:harbor) { Agency.create!(name: "Harborline Talent") }
  let(:email) { Email.create!(email_attributes(subject: "Platform role at Northwind")) }

  let!(:platform) do
    Opportunity.start!(stage: "applied", company: northwind, role_title: "Platform Lead",
                       role_location: "Berlin", role_level: "Staff")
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

  # A modal dialog left in the top layer makes the rest of the page inert, even once it is hidden.
  def expect_page_usable
    expect(page.evaluate_script("document.querySelector('dialog:modal') === null")).to be(true)
  end

  # The confirm screen in the merge dialog: the fields filled in from the other, and those that
  # become Suggested changes.
  def expect_confirm_for(filled:, suggested:)
    within("dialog.mg-dialog[open]") do
      expect(page).to have_css("h2", text: "Merge two")
      expect(all(".mg-filled .mg-label").map(&:text)).to eq(filled)
      expect(all(".mg-suggested .mg-label").map(&:text)).to eq(suggested)
      expect(page).to have_no_css("input[type=radio]")
    end
  end

  it "merges from a Merge suggestion in a dialog over the board, keeping the one further along, then uses its Suggested change" do
    MergeSuggestion.suggest!(platform, duplicate, reason: :similar_role)

    visit root_path(review: "open")
    within("#review-list") { click_link "Merge…" }

    expect_confirm_for(filled: [ "Level" ], suggested: [ "Title" ])
    within("dialog.mg-dialog[open]") do
      expect(find(".mg-col", text: /carries on/i)).to have_text("Platform Engineering Lead")
      expect(find(".mg-stage")).to have_text("Screening")
      expect(find(".mg-suggested li")).to have_text("Platform Lead")
      click_button "Merge"
    end

    expect(page).to have_text("Merged.")
    expect(page).to have_css("#review-list", text: "Review list")
    expect(page).to have_css(".card", count: 1)
    expect(duplicate.reload).to have_attributes(role_title: "Platform Engineering Lead", stage: "screening", role_level: "Staff",
                                                agency: harbor, role_compensation: "€120k")
    expect(duplicate.interviews.size).to eq(1)
    expect(platform.reload.merged_into).to eq(duplicate)
    expect(MergeSuggestion.last).to be_merged

    change = SuggestedChange.sole
    within("#review-list [id$='suggested_change_#{change.id}']") { click_button "Use it" }

    expect(page).to have_no_css("#review-list [id$='suggested_change_#{change.id}']")
    expect(duplicate.reload.role_title).to eq("Platform Lead")
    expect(change.reload).to be_used

    visit opportunity_path(duplicate)
    expect(page).to have_css("details.conv:has(li#email_#{email.id})", text: "Platform role at Northwind")
  end

  it "merges with another Opportunity picked from cards on its page" do
    MergeSuggestion.suggest!(platform, duplicate, reason: :similar_role)
    Opportunity.start!(stage: "applied", role_title: "Somewhere else")

    visit opportunity_path(platform)
    click_link "Merge with…"

    within("dialog.mg-dialog[open]") do
      expect(all(".mg-group h3").map { _1.text.split(" ·").first.downcase }).to eq([ "suggested", "everything else" ])
      expect(find(".mg-group", text: /suggested/i)).to have_text("Same Company, similar Role titles")
      fill_in "Search Opportunities", with: "somewhere"
      expect(page).to have_css(".mg-card", count: 1)
      fill_in "Search Opportunities", with: ""
      click_link "Platform Engineering Lead"
    end

    expect_confirm_for(filled: [ "Level" ], suggested: [ "Title" ])
    within("dialog.mg-dialog[open]") { click_button "Merge" }

    expect(page).to have_text("Merged.")
    expect(page).to have_current_path(opportunity_path(duplicate))
    expect(duplicate.reload).to have_attributes(stage: "screening", role_title: "Platform Engineering Lead")
    expect(page).to have_css("#field-role_title .sug")

    within("#timeline-heading + .tl li", text: "Merged with") { click_button "Undo" }

    expect(page).to have_text("Undone.")
    expect(page).to have_current_path(opportunity_path(duplicate))
    expect(page).to have_no_css(".tl li", text: "Merged with")
    expect(page).to have_no_css("#field-role_title .sug")
    expect(SuggestedChange.count).to eq(0)
    expect(platform.reload.merged_into).to be_nil
    expect(MergeSuggestion.sole).to be_not_same
  end

  it "closes the dialog without merging" do
    visit opportunity_path(platform)
    click_link "Merge with…"
    within("dialog.mg-dialog[open]") { find(".mg-x").click }

    expect(page).to have_no_css("dialog.mg-dialog[open]")
    expect(page).to have_current_path(opportunity_path(platform))
    expect(platform.reload.merged_into).to be_nil
  end

  it "opens the merge dialog when one card is dragged onto another" do
    visit root_path
    card("Platform Engineering Lead").drag_to(card("Platform Lead"))

    expect_confirm_for(filled: [ "Level" ], suggested: [ "Title" ])
    within("dialog.mg-dialog[open]") { click_button "Merge" }

    expect(page).to have_text("Merged.")
    expect_page_usable
    expect(page).to have_css(".card", count: 1)
    expect(platform.reload.merged_into).to eq(duplicate)
  end

  it "shows the same merge as a page when its address is visited" do
    visit new_opportunity_merge_path(platform, other_id: duplicate.id)

    expect(page).to have_css(".mg-page h2", text: "Merge two Opportunities")
    click_button "Merge"

    expect(page).to have_current_path(opportunity_path(duplicate))
    expect(page).to have_text("Merged.")
  end

  it "sends a merged-away Opportunity's page on to the one it went into" do
    HandMerge.new(platform, duplicate).merge!

    visit opportunity_path(duplicate)

    expect(page).to have_current_path(opportunity_path(platform))
  end

  it "merges two Companies from the Company panel" do
    freight = Company.create!(name: "Northwind Freight GmbH")
    other = Opportunity.start!(stage: "applied", company: freight, role_title: "Data Engineer")

    visit opportunity_path(platform)
    within(".company") { click_link "Merge with another Company…" }
    within("dialog.mg-dialog[open]") { click_link "Northwind Freight GmbH" }

    expect_confirm_for(filled: [], suggested: [ "Name" ])
    within("dialog.mg-dialog[open]") { click_button "Merge" }

    expect(page).to have_css("h1", text: "Northwind Freight")
    expect(page).to have_text("Merged.")
    expect(other.reload.company).to eq(northwind)
    expect(freight.reload.merged_into).to eq(northwind)

    within(".tl li", text: "Merged with Northwind Freight GmbH") { click_button "Undo" }

    expect(page).to have_text("Undone.")
    expect(other.reload.company).to eq(freight)
    expect(freight.reload.merged_into).to be_nil
  end

  it "merges two Agencies from the Company panel" do
    talent = Agency.create!(name: "Harborline Talent Partners")
    other = Opportunity.start!(stage: "applied", agency: talent, role_title: "Data Engineer")

    visit opportunity_path(duplicate)
    within(".company") { click_link "Merge with another Agency…" }
    within("dialog.mg-dialog[open]") { click_link "Harborline Talent Partners" }

    expect_confirm_for(filled: [], suggested: [ "Name" ])
    within("dialog.mg-dialog[open]") { click_button "Merge" }

    expect(page).to have_text("Merged.")
    expect_page_usable
    expect(other.reload.agency).to eq(harbor)
    expect(talent.reload.merged_into).to eq(harbor)

    within(".tl li", text: "Merged with Harborline Talent Partners") { click_button "Undo" }

    expect(page).to have_text("Undone.")
    expect(other.reload.agency).to eq(talent)
    expect(talent.reload.merged_into).to be_nil
  end

  it "merges an Agency renamed to another Agency's name into that one, and undoes it from the history" do
    talent = Agency.create!(name: "Harbor Line")
    other = Opportunity.start!(stage: "applied", company: northwind, agency: talent, role_title: "Data Engineer")

    visit opportunity_path(other)
    within("#agency-name") do
      click_button "Harbor Line"
      fill_in "Agency name", with: "Harborline Talent, Inc."
      click_button "Save"
    end

    within("#agency-name") { expect(page).to have_button("Harborline Talent").and have_button("use it") }
    expect(other.reload.agency).to eq(harbor)
    expect(SuggestedChange.sole).to have_attributes(record: harbor, field_name: "name", proposed: "Harborline Talent, Inc.")

    within(".tl li", text: "Merged with Harbor Line") { click_button "Undo" }

    expect(page).to have_text("Undone.")
    within("#agency-name") { expect(page).to have_button("Harbor Line") }
    expect(other.reload.agency).to eq(talent)
    expect(Flag.sole).to be_undone
    expect(SuggestedChange.count).to eq(0)
  end

  it "merges two Contacts from the People list" do
    jo = Contact.new(name: "Jo Park").tap { _1.add_address("jo@northwind.example") }.tap(&:save!)
    joanna = Contact.new(name: "Joanna Park").tap { _1.add_address("joanna@mail.example") }.tap(&:save!)
    platform.participants.create!(contact: jo, part: :recruiter)
    duplicate.participants.create!(contact: joanna, part: :hiring_manager)

    visit opportunity_path(platform)
    within(".company li", text: "Jo Park") { click_link "Merge…" }
    within("dialog.mg-dialog[open]") { click_link "Joanna Park" }

    expect_confirm_for(filled: [], suggested: [ "Name" ])
    within("dialog.mg-dialog[open]") { click_button "Merge" }

    expect(page).to have_text("Merged.")
    expect_page_usable
    within(".company") { expect(page).to have_css(".pl-person", count: 1).and have_css(".pl-person .sug") }
    expect(SuggestedChange.sole).to have_attributes(record: jo, field_name: "name", proposed_value: "Joanna Park")
    within(".company li", text: "Jo Park") { click_link "Merge…" }
    expect(page).to have_css("dialog.mg-dialog[open]")
    expect(jo.reload.addresses.map(&:address)).to contain_exactly("jo@northwind.example", "joanna@mail.example")
    expect(jo.participants.map(&:part)).to contain_exactly("recruiter", "hiring_manager")
  end
end
