require "rails_helper"

RSpec.describe "Sync now", type: :request do
  include ActiveJob::TestHelper

  it "queues a poll of every Inbox and says so" do
    Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "secret")
    Setting.current.update!(setup_finished_at: Time.current)

    get root_path
    expect(response.body).to include("Sync now")

    post sync_path

    expect(SyncInboxesJob).to have_been_enqueued
    expect(response).to redirect_to(root_path)
    expect(flash[:notice]).to start_with("Sync started")
  end

  it "points to Settings when no Inbox can be read" do
    Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "old").failing!("Invalid credentials")
    Setting.current.update!(setup_finished_at: Time.current)

    post sync_path

    expect(SyncInboxesJob).not_to have_been_enqueued
    expect(flash[:alert]).to include("Settings")
  end
end
