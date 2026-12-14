require "rails_helper"

RSpec.describe "Home", type: :system do
  include ActiveSupport::Testing::TimeHelpers

  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:harbor) { Agency.create!(name: "Harborline Talent") }

  def opportunity(stage, **attributes)
    Opportunity.start!(stage:, **attributes)
  end

  def card(title)
    find(".card", text: title)
  end

  def column(name)
    find(".col", text: /\A#{name}\b/)
  end

  it "shows the coming week's Interviews and the open Opportunities by Stage" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      screening = opportunity("screening", company: northwind, agency: harbor, role_title: "Staff Engineer")
      Interview.create!(opportunity: screening, kind: :phone_screen, status: :scheduled,
                        starts_at: Time.zone.local(2026, 12, 10, 14, 30))
      Interview.create!(opportunity: screening, kind: :technical, status: :scheduled,
                        starts_at: Time.zone.local(2026, 12, 20, 14))
      opportunity("rejected", role_title: "Platform Lead", agency: harbor)

      visit root_path

      within ".week" do
        expect(find(".wk-d.today")).to have_text("Tue 8")
        expect(find(".wk-d", text: "Thu 10")).to have_text("Northwind Freight").and have_text("Phone screen")
        expect(page).to have_no_text("Technical")
      end
      within(column("Screening")) do
        expect(card("Staff Engineer")).to have_text("NF").and have_text("via Harborline Talent")
          .and have_text("Phone screen · Thu 10 Dec, 2:30 PM")
      end
      expect(column("Closed")).to have_text("Platform Lead")
      expect(page).to have_button("Sync now", disabled: false).and have_link("Review list 0")
    end
  end

  it "shows the owner's Follow-ups in the week and on the card until they are done" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      applied = opportunity("applied", company: northwind, role_title: "Staff Engineer")
      references = applied.follow_ups.add_by_hand!(what: "Send the references", due_on: Date.new(2026, 12, 7))
      applied.follow_ups.add_by_hand!(what: "Book the call", due_on: Date.new(2026, 12, 11))

      visit root_path

      expect(find(".wk-d.latecol")).to have_css(".wk-i.late", text: "Send the references")
      expect(find(".wk-d", text: "Fri 11")).to have_text("Book the call")
      within(column("Applied")) { expect(card("Staff Engineer")).to have_css(".nl.late", text: "Send the references") }

      references.done!
      visit root_path

      expect(find(".wk-d.latecol")).to have_text("none")
      within(column("Applied")) { expect(card("Staff Engineer")).to have_css(".nl.you:not(.late)", text: "Book the call") }

      applied.follow_ups.open.each(&:not_needed!)
      visit root_path

      within(column("Applied")) { expect(card("Staff Engineer")).to have_css(".nl.them", text: "Waiting on them") }
    end
  end

  it "moves a card to another open Stage by hand" do
    applied = opportunity("applied", company: northwind, role_title: "Staff Engineer")

    visit root_path
    card("Staff Engineer").drag_to(column("Interviewing"))

    expect(column("Interviewing")).to have_css(".card", text: "Staff Engineer")
    expect(applied.reload.stage).to eq("interviewing")
    expect(applied.stage_changes.last).to have_attributes(from_stage: "applied", to_stage: "interviewing", cause: "by_hand")
  end

  it "asks which final Stage when a card is dropped on Closed" do
    applied = opportunity("applied", company: northwind, role_title: "Staff Engineer")

    visit root_path
    card("Staff Engineer").drag_to(column("Closed"))
    within("dialog[open]") { click_button "Withdrawn" }

    expect(column("Closed")).to have_css(".card", text: "Staff Engineer")
    expect(page.evaluate_script("document.querySelector('dialog:modal') === null")).to be(true)
    expect(applied.reload.stage).to eq("withdrawn")
  end

  it "leaves the Stage alone when closing is cancelled" do
    applied = opportunity("applied", company: northwind, role_title: "Staff Engineer")

    visit root_path
    card("Staff Engineer").drag_to(column("Closed"))
    within("dialog[open]") { click_button "Cancel" }

    expect(page).to have_no_css("dialog[open]")
    expect(column("Applied")).to have_css(".card", text: "Staff Engineer")
    expect(applied.reload.stage).to eq("applied")
  end
end
