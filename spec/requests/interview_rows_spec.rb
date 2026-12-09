require "rails_helper"

# Contact profiles spec, section 10: the exact text and links of the Interview rows on the
# Opportunity page. The layout lives in spec/system/interview_rows_spec.rb.
RSpec.describe "Interview rows on the Opportunity page", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:opportunity) { Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Northwind Freight")) }

  def row(page, kind) = page.css(".ir").find { _1.at_css("b").text == kind }

  # Times as the owner reads them, in their display time zone.
  around { |example| Time.use_zone(Setting.current.display_time_zone) { example.run } }

  it "shows each Interview's own lines and every Contact on it with their initials and parts" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      priya = Contact.create!(name: "Priya Shah")
      priya.add_address("priya@northwind.example") && priya.save!
      wei = Contact.create!(name: "Wei Chen")
      kofi = Contact.create!(name: "Kofi Mensah")
      Participant.create!(contact: priya, opportunity:, part: :interviewer)
      Participant.create!(contact: priya, opportunity:, part: :recruiter)
      Participant.create!(contact: wei, opportunity:, part: :interviewer)
      Participant.create!(contact: wei, opportunity:, part: :hiring_manager)
      Participant.create!(contact: kofi, opportunity:, part: :interviewer)
      screen = Interview.create!(opportunity:, kind: :phone_screen, status: :done,
                                 starts_at: Time.zone.local(2026, 11, 20, 10), contacts: [ priya ])
      technical = Interview.create!(opportunity:, kind: :technical, status: :scheduled,
                                    starts_at: Time.zone.local(2026, 12, 7, 13), contacts: [ wei, kofi ],
                                    notes: "Moved at their request.")
      technical.update!(starts_at: Time.zone.local(2026, 12, 9, 13))
      Interview.create!(opportunity:, kind: :onsite, status: :cancelled)

      get opportunity_path(opportunity)

      page = Nokogiri::HTML(response.body)
      screen_row = row(page, "Phone screen")
      expect(screen_row.at_css(".ir-lines").text.squish).to include("Round 1 · Done Phone screen Fri 20 Nov, 10:00 AM")
      expect(screen_row.at_css(".ir-lines a[download]")["href"]).to eq(interview_path(screen, format: :ics))
      expect(screen_row.at_css(".fold summary").text).to eq("Same as…")
      expect(screen_row.css(".fold option").map(&:text))
        .to eq([ "Technical · scheduled · Wed 9 Dec, 1:00 PM", "Onsite · cancelled" ])
      people = screen_row.css(".ir-person")
      expect(people.map { _1.text.squish }).to eq([ "PS Priya Shah · Recruiter, Interviewer" ])
      expect(people.first.at_css(".ir-slot").text).to be_blank

      technical_row = row(page, "Technical")
      expect(technical_row.at_css(".ir-lines").text.squish).to include(
        "Round 2 · Scheduled Technical Wed 9 Dec, 1:00 PM Moved from Mon 7 Dec, 1:00 PM Moved at their request.")
      expect(technical_row.at_css(".ir-lines s").text).to eq("Mon 7 Dec, 1:00 PM")
      expect(technical_row.css(".ir-person").map { _1.text.squish })
        .to eq([ "WC Wei Chen · Hiring manager, Interviewer", "KM Kofi Mensah · Interviewer" ])

      expect(row(page, "Onsite").at_css(".ir-lines").text.squish).to start_with("Cancelled Onsite")
    end
  end
end
