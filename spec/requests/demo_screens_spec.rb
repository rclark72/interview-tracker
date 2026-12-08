require "rails_helper"

# The demo fills every screen of the tracker, and each one renders with it.
RSpec.describe "Screens with the demo loaded", type: :request do
  before { DemoLoader.call(time_zone: "Eastern Time (US & Canada)") }

  it "renders the board, every Opportunity, the Filtered emails and Settings" do
    paths = [ root_path, filtered_emails_path, settings_path ] + Opportunity.unmerged.map { opportunity_path(_1) }

    paths.each do |path|
      get path
      expect(response).to have_http_status(:ok), "#{path} answered #{response.status}"
    end
  end
end
