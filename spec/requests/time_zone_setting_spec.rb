require "rails_helper"

RSpec.describe "Time zone setting", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:opportunity) { Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Acme")) }

  # 15:00 UTC on a winter day: 10:00 in New York, 07:00 in Los Angeles. Set in London.
  let!(:interview) do
    Interview.create!(opportunity:, kind: :technical, status: :scheduled,
                      starts_at: Time.utc(2026, 12, 10, 15, 0), time_zone: "Europe/London")
  end

  it "shows times in Eastern by default, even for an Interview set in another zone" do
    expect(Setting.current.time_zone).to eq("Eastern Time (US & Canada)")

    get opportunity_path(opportunity)

    expect(response.body).to include("Thu 10 Dec, 10:00 AM")
    expect(response.body).not_to include("3:00 PM")
  end

  it "shows every page in the zone picked in Settings" do
    patch settings_time_zone_path, params: { setting: { time_zone: "Pacific Time (US & Canada)" } }
    expect(response).to redirect_to(settings_path)
    expect(flash[:notice]).to eq("Time zone saved.")

    get opportunity_path(opportunity)
    expect(response.body).to include("Thu 10 Dec, 7:00 AM")

    travel_to(Time.utc(2026, 12, 10, 12, 0)) do
      get root_path
      expect(response.body).to include("7:00 AM · Technical")
    end
  end

  it "counts today in the chosen zone on Home" do
    # 02:00 UTC on the 11th is still the evening of the 10th in New York.
    travel_to(Time.utc(2026, 12, 11, 2, 0)) do
      get root_path
      expect(response.body).to include("Thu 10 · today")
    end
  end

  it "refuses a zone it doesn't know" do
    patch settings_time_zone_path, params: { setting: { time_zone: "Mars/Olympus" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Time zone is not a known time zone")
    expect(Setting.current.time_zone).to eq("Eastern Time (US & Canada)")
  end

  it "offers the US zones first on the Settings page" do
    get settings_path

    expect(response.body).to include("Show times in", "Eastern Time (US &amp; Canada)")
  end
end
