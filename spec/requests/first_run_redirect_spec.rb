require "rails_helper"

# Any page opens the welcome while setup hasn't finished, the demo isn't loaded and the tracker is
# empty. Settings is exempt (onboarding spec, section 3).
RSpec.describe "First-run redirect", type: :request do
  it "sends a newcomer on an empty tracker to the welcome" do
    get root_path

    expect(response).to redirect_to(welcome_path)
    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Set up your tracker")
  end

  it "still lets the owner reach Settings" do
    get settings_path

    expect(response).to have_http_status(:ok)
  end

  it "leaves the tracker alone once setup has finished" do
    Setting.current.update!(setup_finished_at: Time.current)

    get root_path

    expect(response).to have_http_status(:ok)
  end

  it "leaves the tracker alone while the demo is loaded" do
    Setting.current.update!(demo_loaded: true)

    get root_path

    expect(response).to have_http_status(:ok)
  end

  it "leaves the tracker alone once it isn't empty" do
    Opportunity.start!(role_title: "Staff Engineer")

    get root_path

    expect(response).to have_http_status(:ok)
  end
end
