require "rails_helper"

# Finish, Finish later and the setup banners (onboarding spec, section 6). The journeys are in
# spec/system/first_run_spec.rb and spec/system/blocked_finish_spec.rb; this covers the rest.
RSpec.describe "Finishing setup", type: :request do
  include ActiveJob::TestHelper

  def page = Nokogiri::HTML(response.body)
  def banners = page.css(".banner").map { _1.text.squish }

  def connected_inbox(address = "jordan.lee@gmail.com")
    Inbox.create!(provider: :gmail, address:, app_password: "abcdefghijklmnop").tap(&:connected!)
  end

  it "says Emails wait when Finish is reached without an LLM key" do
    connected_inbox
    Setting.current.open_setup_step!("finish")

    get setup_path

    expect(page.at_css(".setup-now").text.squish).to include(
      "Finishing starts reading the last two months of jordan.lee@gmail.com.",
      "Without an LLM key your mail is read, but Emails wait until you add one."
    )
  end

  it "won't finish without a connected Inbox" do
    Inbox.create!(provider: :gmail, address: "jordan.lee@gmail.com", app_password: "refused").failing!("Invalid credentials")

    post setup_finish_path

    expect(response).to redirect_to(setup_path(anchor: "setup-finish"))
    expect(Setting.current.setup_finished_at).to be_nil
    expect(SyncInboxesJob).not_to have_been_enqueued
  end

  it "reads no mail until setup finishes" do
    connected_inbox
    allow(InboxPoll).to receive(:call)

    SyncInboxesJob.perform_now
    expect(InboxPoll).not_to have_received(:call)

    post setup_finish_path
    perform_enqueued_jobs(only: SyncInboxesJob)
    expect(InboxPoll).to have_received(:call).once
  end

  it "asks for an LLM key after the Backfill, until one is saved" do
    inbox = connected_inbox
    post setup_finish_path
    follow_redirect!
    expect(banners).to include(
      "Reading the last two months of jordan.lee@gmail.com… Opportunities appear on the board as they're found.",
      "Add an LLM key to start reading your mail. Emails wait until then. Add a key"
    )

    inbox.update!(backfilled_at: Time.current)
    get root_path
    expect(banners.grep(/Reading the last two months/)).to be_empty
    expect(page.at_css(".banner a[href='/settings#llm']").text).to eq("Add a key")

    Setting.current.update!(anthropic_api_key: "sk-ant-saved")
    get root_path
    expect(banners.grep(/LLM key/)).to be_empty
  end

  it "counts steps left on the Finish setting up banner and shows it nowhere in setup itself" do
    Opportunity.create!(stage: "applied") # not an empty tracker
    Setting.current.complete_setup_step!("time_zone", "done")
    Setting.current.complete_setup_step!("mail", "done")
    Setting.current.complete_setup_step!("llm", "skipped")

    get root_path
    expect(banners).to include("Finish setting up: 4 of 6 steps left (next: First Inbox). Resume or try it with demo data.")
    expect(page.at_css(".banner a", text: "Resume")["href"]).to eq(setup_path(anchor: "setup-inbox"))

    get setup_path
    expect(banners.grep(/Finish setting up/)).to be_empty
  end
end
