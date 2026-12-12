require "rails_helper"

# The demo fills every screen of the tracker, and each one renders with it.
RSpec.describe "Screens with the demo loaded", type: :request do
  before { DemoLoader.call(time_zone: "Eastern Time (US & Canada)") }

  it "renders the board, every Opportunity and merge page, the Filtered emails, Settings and each .ics" do
    paths = [ root_path, filtered_emails_path, settings_path ] +
      Opportunity.unmerged.flat_map { [ opportunity_path(_1), new_opportunity_merge_path(_1) ] } +
      Interview.where.not(starts_at: nil).map { interview_path(_1, format: :ics) } +
      Company.unmerged.map { new_company_merge_path(_1) } +
      Contact.unmerged.map { new_contact_merge_path(_1) }

    paths.each do |path|
      get path
      expect(response).to have_http_status(:ok), "#{path} answered #{response.status}"
    end
  end
end
