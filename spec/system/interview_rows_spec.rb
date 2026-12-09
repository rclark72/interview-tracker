require "rails_helper"

# Contact profiles spec, section 10: each Interview is a wide row, the Interview's own lines on the
# left and every Contact on it on the right; on a phone the people drop below.
RSpec.describe "Interviews as wide rows", type: :system do
  include ActiveSupport::Testing::TimeHelpers

  # Where an element sits on screen, to tell beside from below.
  def box_of(node)
    page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", node)
  end

  def row(kind) = find(".ir", text: kind)

  it "shows each Interview's lines beside its people on a desktop, and above them on a phone" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      opportunity = Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Northwind Freight"))
      priya = Contact.create!(name: "Priya Shah")
      priya.add_address("priya@northwind.example") && priya.save!
      wei = Contact.create!(name: "Wei Chen")
      kofi = Contact.create!(name: "Kofi Mensah")
      Participant.create!(contact: priya, opportunity:, part: :recruiter)
      Participant.create!(contact: priya, opportunity:, part: :interviewer)
      Participant.create!(contact: wei, opportunity:, part: :hiring_manager)
      Participant.create!(contact: wei, opportunity:, part: :interviewer)
      Participant.create!(contact: kofi, opportunity:, part: :interviewer)
      screen = Interview.create!(opportunity:, kind: :phone_screen, status: :done,
                                 starts_at: Time.zone.local(2026, 11, 20, 10), contacts: [ priya ])
      technical = Interview.create!(opportunity:, kind: :technical, status: :scheduled,
                                    starts_at: Time.zone.local(2026, 12, 7, 13), contacts: [ wei, kofi ],
                                    notes: "Moved at their request.")
      technical.update!(starts_at: Time.zone.local(2026, 12, 9, 13))

      visit opportunity_path(opportunity)

      expect(page).to have_css(".ir", count: 2)
      within(row("Phone screen")) do
        within(".ir-lines") do
          expect(page).to have_text("Round 1 · Done").and have_text("Fri 20 Nov, 10:00 AM")
          expect(page).to have_link(".ics", href: interview_path(screen, format: :ics))
          expect(page).to have_css("summary", text: "Same as…")
        end
        within(".ir-people") do
          expect(page).to have_css(".ir-person", count: 1)
          within(".ir-person", text: "Priya Shah") do
            expect(page).to have_css(".ir-av", text: "PS")
            expect(page).to have_text("Recruiter, Interviewer")
            expect(page).to have_css(".ir-status", text: "priya@northwind.example")
          end
        end
      end
      within(row("Technical")) do
        within(".ir-lines") do
          expect(page).to have_text("Round 2 · Scheduled").and have_text("Wed 9 Dec, 1:00 PM")
          expect(page).to have_css("s", text: "Mon 7 Dec, 1:00 PM")
          expect(page).to have_text("Moved at their request.").and have_link(".ics")
        end
        within(".ir-people") do
          expect(page).to have_css(".ir-person", count: 2)
          expect(find(".ir-person", text: "Wei Chen")).to have_css(".ir-av", text: "WC")
            .and have_text("Hiring manager, Interviewer")
          expect(find(".ir-person", text: "Kofi Mensah")).to have_css(".ir-av", text: "KM")
            .and have_text("Interviewer")
        end
      end

      lines = box_of(row("Technical").find(".ir-lines"))
      people = box_of(row("Technical").find(".ir-people"))
      expect(people["left"]).to be >= lines["right"]
      expect(people["top"]).to be < lines["bottom"]

      page.current_window.resize_to(390, 844)

      expect(page).to have_css(".ir", count: 2)
      lines = box_of(row("Technical").find(".ir-lines"))
      people = box_of(row("Technical").find(".ir-people"))
      expect(people["top"]).to be >= lines["bottom"]
      expect(row("Technical")).to have_text("Wei Chen").and have_text("Kofi Mensah").and have_text("Wed 9 Dec, 1:00 PM")
    end
  end
end
