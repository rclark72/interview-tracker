require "rails_helper"
require Rails.root.join("db/migrate/20261208000054_finish_setup_for_existing_owners")

# Owners who already have mail never see first run: the migration marks their setup finished
# (onboarding spec, section 3).
RSpec.describe "Finishing setup for existing owners", type: :request do
  def migrate
    ActiveRecord::Migration.suppress_messages { FinishSetupForExistingOwners.new.migrate(:up) }
  end

  it "marks setup finished on a database that already has an Email, and opens the tracker" do
    Email.create!(email_attributes)

    migrate

    expect(Setting.current).to have_attributes(persisted?: true, setup_finished_at: be_present)
    get root_path
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("Set up your tracker")
  end

  it "keeps the rest of an existing owner's Settings" do
    Setting.current.update!(time_zone: "London", anthropic_api_key: "sk-ant-kept")
    Email.create!(email_attributes)

    migrate

    expect(Setting.sole).to have_attributes(time_zone: "London", anthropic_api_key: "sk-ant-kept", setup_finished_at: be_present)
  end

  it "leaves a database without Emails to first run" do
    Inbox.create!(provider: :gmail, address: "owner@gmail.com", app_password: "abcd efgh ijkl mnop")

    migrate

    expect(Setting.current.setup_finished_at).to be_nil
    get root_path
    expect(response).to redirect_to(welcome_path)
  end
end
