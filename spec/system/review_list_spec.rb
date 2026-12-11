require "rails_helper"

RSpec.describe "Review list", type: :system do
  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:offer_email) { Email.create!(email_attributes(subject: "Your offer from Northwind")) }
  let(:title_email) { Email.create!(email_attributes(subject: "Updated job description")) }

  let!(:offer) do
    Opportunity.start!(stage: "interviewing", company: northwind, role_title: "Staff Engineer").tap do |opportunity|
      OpportunityEmail.create!(opportunity:, email: offer_email)
      StageChanges.read_from_email(opportunity, "offer", email: offer_email)
      Flag.create!(record: opportunity, email: offer_email, change_kind: :stage, field_name: "stage",
                   before_value: "interviewing", after_value: "offer", reason: :offer_or_final_stage)
    end
  end
  let!(:platform) do
    Opportunity.start!(stage: "applied", company: northwind, role_title: "Platform Lead").tap do |opportunity|
      OpportunityEmail.create!(opportunity:, email: title_email)
      opportunity.edit_by_hand!(:role_title, "Platform Lead")
      opportunity.suggested_changes.create!(field_name: "role_title", proposed_value: "Head of Platform", email: title_email)
    end
  end
  let!(:duplicate) { Opportunity.start!(stage: "applied", company: northwind, role_title: "Platform Engineering Lead") }
  let!(:quiet) { Opportunity.start!(stage: "screening", company: northwind, role_title: "Data Engineer") }
  let!(:merge) do
    MergeSuggestion.create!(record: platform, other_record: duplicate, email: title_email,
                            reason: "Same Company and similar Role titles")
  end

  def card(title)
    find(".card", text: title)
  end

  def item(text)
    find("#review-list .ri", text:)
  end

  it "shows the count and a dot on each card with open review items" do
    visit root_path

    expect(page).to have_link("Review list 3")
    expect(card("Staff Engineer")).to have_css(".pip")
    expect(card("Platform Lead")).to have_css(".pip")
    expect(card("Platform Engineering Lead")).to have_css(".pip")
    expect(card("Data Engineer")).to have_no_css(".pip")
  end

  it "works through a Flag, a Suggested change and a Merge suggestion from the drawer" do
    visit root_path
    click_link "Review list 3"

    within("#review-list") do
      expect(item("Stage moved from Interviewing to Offer")).to have_link("Northwind Freight · Staff Engineer", href: opportunity_path(offer))
        .and have_link("Your offer from Northwind", href: opportunity_path(offer, anchor: "email_#{offer_email.id}"))
      within(item("Stage moved from Interviewing to Offer")) { click_button "Undo" }
    end

    expect(page).to have_link("Review list 2")
    expect(offer.reload.stage).to eq("interviewing")
    expect(offer.stage_changes.last).to have_attributes(to_stage: "interviewing", cause: "by_hand")

    within("#review-list") do
      expect(page).to have_no_text("Stage moved")
      expect(item("Head of Platform")).to have_text("locked")
        .and have_link("Updated job description", href: opportunity_path(platform, anchor: "email_#{title_email.id}"))
      within(item("Head of Platform")) { click_button "Use it" }
    end

    expect(page).to have_link("Review list 1")
    expect(platform.reload.role_title).to eq("Head of Platform")

    within("#review-list") do
      within(item("Same Company and similar Role titles")) do
        expect(page).to have_link("Northwind Freight · Head of Platform", href: opportunity_path(platform))
          .and have_link("Northwind Freight · Platform Engineering Lead", href: opportunity_path(duplicate))
          .and have_link("Merge…", href: new_opportunity_merge_path(platform, other_id: duplicate.id))
        click_button "Not the same"
      end
    end

    expect(page).to have_link("Review list 0")
    within("#review-list") { expect(page).to have_text("All clear.") }
    expect(merge.reload).to be_not_same
    expect(page).to have_no_css(".card .pip")

    click_link "Close"
    expect(page).to have_no_css("#review-list")
  end

  it "merges two Companies from their Merge suggestion, then keeps two Contacts it brought together apart" do
    sam = Contact.create!(name: "Sam Ortiz", employer: northwind)
    freight = Company.create!(name: "Northwind")
    Contact.new(name: "Sam", employer: freight).tap { _1.add_address("sam@northwind.example") }.tap(&:save!)
    Opportunity.start!(stage: "applied", company: freight, role_title: "Site Reliability Engineer")

    visit root_path
    click_link "Review list 4"

    within("#review-list") do
      within(item("Close names: every word of one is in the other")) do
        expect(page).to have_text("Companies: Northwind Freight and Northwind")
        click_link "Merge…"
      end
    end

    within("dialog.mg-dialog[open]") do
      expect(page).to have_css("h2", text: "Merge two")
      expect(all(".mg-label").map(&:text)).to eq([ "Name" ])
      click_button "Merge"
    end

    expect(page).to have_text("Merged.")
    expect(freight.reload.merged_into).to eq(northwind)
    expect(Opportunity.find_by(role_title: "Site Reliability Engineer").company).to eq(northwind)
    # The Merge kept Northwind Freight's name and left the other as a Suggested change (ADR 0004).
    expect(northwind.suggested_changes.open.sole).to have_attributes(field_name: "name", proposed_value: "Northwind")

    visit root_path(review: "open")
    expect(page).to have_link("Review list 5")
    within("#review-list") do
      expect(page).to have_no_text("Close names")
      within(item("Same first name, and one is known by first name only")) do
        expect(page).to have_text("Contacts at Northwind Freight: Sam Ortiz and Sam (sam@northwind.example)")
          .and have_link("Merge…", href: new_contact_merge_path(sam, other_id: Contact.find_by(name: "Sam").id))
        click_button "Not the same"
      end
    end

    expect(page).to have_link("Review list 4")
    within("#review-list") { expect(page).to have_no_text("Same first name") }
    expect(Merge.not_same?(sam, Contact.find_by(name: "Sam"))).to be(true)
  end

  it "confirms a Flag and keeps the change" do
    visit root_path(review: "open")
    within(item("Stage moved from Interviewing to Offer")) { click_button "Confirm" }

    expect(page).to have_link("Review list 2")
    expect(offer.reload.stage).to eq("offer")
    expect(Flag.last).to be_confirmed
  end

  it "keeps the owner's value" do
    visit root_path(review: "open")
    within(item("Head of Platform")) { click_button "Keep mine" }

    expect(page).to have_link("Review list 2")
    expect(platform.reload.role_title).to eq("Platform Lead")
  end

  it "shows an Opportunity's own review items on its page, and the source Email among its Conversations" do
    visit opportunity_path(platform)

    within(find("section", text: /\AReview/)) do
      expect(page).to have_text("Head of Platform").and have_text("Same Company and similar Role titles")
      expect(page).to have_no_text("Stage moved")
    end
    expect(page).to have_css("details.conv:has(li#email_#{title_email.id})", text: "Updated job description")
  end

  it "shows a move to Ghosted, which no Email caused, and undoes it by hand" do
    spec_inbox.update!(backfilled_at: 30.days.ago)
    quiet.stage_changes.update_all(changed_at: 20.days.ago)
    StageChanges.sweep_quiet_periods!(now: Time.current)

    visit root_path(review: "open")
    within(item("Stage moved from Screening to Ghosted")) do
      expect(page).to have_text("the Quiet period ran out")
      expect(page).to have_link("Northwind Freight · Data Engineer", href: opportunity_path(quiet))
      click_button "Undo"
    end

    expect(page).to have_link("Review list 3")
    expect(quiet.reload.stage).to eq("screening")
  end

  it "shows a Flag on an Interview against the Interview's Opportunity" do
    interview_email = Email.create!(email_attributes(subject: "Let's set up a phone screen"))
    OpportunityEmail.create!(opportunity: quiet, email: interview_email)
    interview = quiet.interviews.create!(kind: :phone_screen, status: :proposed)
    Flag.create!(record: interview, email: interview_email, change_kind: :created, reason: :low_confidence)

    visit root_path

    expect(card("Data Engineer")).to have_css(".pip")
    click_link "Review list 4"
    within("#review-list") do
      expect(item("New Phone screen interview added")).to have_link("Northwind Freight · Data Engineer", href: opportunity_path(quiet))
      within(item("New Phone screen interview added")) { click_button "Undo" }
    end

    expect(page).to have_link("Review list 3")
    expect(Interview.exists?(interview.id)).to be(false)
  end
end
