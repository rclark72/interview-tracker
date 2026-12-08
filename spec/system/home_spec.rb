require "rails_helper"

RSpec.describe "Home", type: :system do
  let!(:acme) { Company.create!(name: "Acme Robotics") }
  let!(:harbor) { Agency.create!(name: "Harborline Talent") }
  let!(:opportunity) do
    Opportunity.start!(stage: :applied, company: acme, agency: harbor, role_title: "Staff Engineer", at: 3.days.ago)
  end

  def column(name)
    find(".col", text: name, match: :first) { _1.find("h2").text.start_with?(name) }
  end

  def card
    find("##{ActionView::RecordIdentifier.dom_id(opportunity)}")
  end

  it "shows the week strip and the board" do
    interview_at = 2.days.from_now.change(hour: 15)
    Interview.create!(opportunity:, kind: :technical, status: :scheduled, starts_at: interview_at, duration_minutes: 60)

    visit root_path

    expect(page).to have_css(".wk-d", count: 8)
    expect(page).to have_css(".wk-d.today[data-day='#{Date.current.iso8601}']", text: "today")
    within ".wk-d[data-day='#{interview_at.to_date.iso8601}']" do
      expect(page).to have_text("Acme Robotics")
      expect(page).to have_text("3:00 PM · Technical")
    end

    expect(page).to have_css(".col h2", count: 6)
    within column("Applied") do
      expect(page).to have_text("AR")
      expect(page).to have_text("via Harborline Talent")
      expect(page).to have_text("Staff Engineer")
      expect(page).to have_text("Technical · #{interview_at.strftime('%a %-d %b')}, 3:00 PM")
    end
    expect(page).to have_button("Sync now", disabled: true)
    expect(page).to have_button("Review list 0", disabled: true)
  end

  it "changes the Stage by hand when a card is dragged to another column" do
    visit root_path

    card.drag_to(column("Interviewing"))

    expect(column("Interviewing")).to have_text("Staff Engineer")
    expect(column("Applied")).to have_no_text("Staff Engineer")
    expect(opportunity.reload.stage).to eq("interviewing")
    expect(opportunity.stage_changes.last).to have_attributes(from_stage: "applied", to_stage: "interviewing", cause: "by_hand")
  end

  it "asks which final Stage when a card is dropped on Closed" do
    visit root_path

    card.drag_to(column("Closed"))

    within "dialog[open]" do
      expect(page).to have_text("Close Acme Robotics")
      expect(page).to have_button("Rejected")
      click_button "Withdrawn"
    end

    expect(column("Closed")).to have_text("Withdrawn")
    expect(opportunity.reload.stage).to eq("withdrawn")
    expect(opportunity.stage_changes.last.cause).to eq("by_hand")
  end

  it "leaves the Stage alone when closing is cancelled" do
    visit root_path

    card.drag_to(column("Closed"))
    within("dialog[open]") { click_button "Cancel" }

    expect(page).to have_no_css("dialog[open]")
    expect(column("Applied")).to have_text("Staff Engineer")
    expect(opportunity.reload.stage).to eq("applied")
  end
end
