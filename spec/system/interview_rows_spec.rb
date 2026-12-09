require "rails_helper"

# Contact profiles spec, section 10: each Interview is a wide row, the Interview's own lines on the
# left and every Contact on it on the right; on a phone the people drop below. The exact text and
# links are in spec/requests/interview_rows_spec.rb.
RSpec.describe "Interviews as wide rows", type: :system do
  # Where an element sits on screen, to tell beside from below.
  def box_of(node)
    page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", node)
  end

  def row(kind) = find(".ir", text: kind)

  # Everything an Interview card showed before the rows, still on screen: its time, earlier times,
  # notes, .ics link and "Same as…" fold, and each person with their initials and parts.
  def expect_whole_row(row, people:)
    within(row) do
      within(".ir-lines") do
        expect(page).to have_css(".ir-time").and have_css(".ir-earlier s").and have_css(".ir-notes")
        expect(page).to have_css("a[download][href$='.ics']").and have_css("details.fold summary")
      end
      within(".ir-people") do
        expect(page).to have_css(".ir-person", count: people)
        expect(page).to have_css(".ir-person .ir-av", count: people).and have_css(".ir-person .ir-parts", count: people)
      end
    end
  end

  it "shows each Interview's lines beside its people on a desktop, and above them on a phone, losing nothing" do
    opportunity = Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Northwind Freight"))
    priya = Contact.create!(name: "Priya Shah")
    wei = Contact.create!(name: "Wei Chen")
    kofi = Contact.create!(name: "Kofi Mensah")
    Participant.create!(contact: priya, opportunity:, part: :recruiter)
    Participant.create!(contact: wei, opportunity:, part: :hiring_manager)
    Participant.create!(contact: kofi, opportunity:, part: :interviewer)
    Interview.create!(opportunity:, kind: :phone_screen, status: :done, starts_at: 3.weeks.ago, contacts: [ priya ])
    technical = Interview.create!(opportunity:, kind: :technical, status: :scheduled, starts_at: 1.day.ago,
                                  contacts: [ wei, kofi ], notes: "Moved at their request.")
    technical.update!(starts_at: 2.days.from_now)

    visit opportunity_path(opportunity)

    expect(page).to have_css(".ir", count: 2)
    expect(row("Phone screen")).to have_css(".ir-person", count: 1)
    expect_whole_row(row("Technical"), people: 2)
    lines = box_of(row("Technical").find(".ir-lines"))
    people = box_of(row("Technical").find(".ir-people"))
    expect(people["left"]).to be >= lines["right"]
    expect(people["top"]).to be < lines["bottom"]

    page.current_window.resize_to(390, 844)

    expect(page).to have_css(".ir", count: 2)
    expect_whole_row(row("Technical"), people: 2)
    expect(box_of(row("Technical"))["right"]).to be <= 390
    lines = box_of(row("Technical").find(".ir-lines"))
    people = box_of(row("Technical").find(".ir-people"))
    expect(people["top"]).to be >= lines["bottom"]
    expect(people["left"]).to be < lines["right"]
  end
end
