require "rails_helper"

RSpec.describe "Interview .ics download", type: :request do
  let(:opportunity) do
    Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Northwind Freight"),
                       role_title: "Staff Engineer")
  end

  it "gives a scheduled Interview as a calendar event at its time" do
    interview = Interview.create!(opportunity:, kind: :technical, status: :scheduled, duration_minutes: 45,
                                  starts_at: Time.utc(2026, 12, 10, 22, 30), time_zone: "America/Los_Angeles",
                                  calendar_uid: "abc123@calendar.example", notes: "Bring the system design")

    get interview_path(interview, format: :ics)

    expect(response.media_type).to eq("text/calendar")
    expect(response.headers["Content-Disposition"]).to include("attachment").and include(".ics")
    event = Icalendar::Calendar.parse(response.body).first.events.first
    expect(event.uid.to_s).to eq("abc123@calendar.example")
    expect(event.summary.to_s).to eq("Technical interview · Northwind Freight")
    expect(event.dtstart.to_time.utc).to eq(Time.utc(2026, 12, 10, 22, 30))
    expect(event.dtend.to_time.utc).to eq(Time.utc(2026, 12, 10, 23, 15))
    expect(event.description.to_s).to include("Staff Engineer").and include("Bring the system design")
  end

  it "has nothing to give for a proposed Interview with no time yet" do
    interview = Interview.create!(opportunity:, kind: :onsite, status: :proposed)

    get interview_path(interview, format: :ics)

    expect(response).to have_http_status(:not_found)
  end
end
