require "rails_helper"

RSpec.describe "Filtered emails", type: :system do
  include ActiveJob::TestHelper

  let(:server) { FakeImap.new }
  let(:inbox) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "app-pass") }
  let(:answer) { { "relevant" => false, "reason" => "A newsletter.", "opportunities" => [] } }

  before { allow(Imap::Session).to receive(:connect).and_return(server) }

  # Delivers a message to the fake server, syncs it and stops it at the prefilter.
  def filtered(from:, subject:, rule:, body: "Hello")
    message_id = "<#{SecureRandom.uuid}@spec.example>"
    header = mail_header(message_id:, from:, subject:)
    server.deliver("INBOX", header:, raw: "#{header}#{body}")
    InboxSync.call(inbox, today: Date.new(2026, 12, 8))
    inbox.update!(backfilled_at: Time.current) # as InboxPoll records once the first sync is done
    Email.find_by!(message_id:).tap { _1.update!(processing_state: :filtered, prefilter_rule: rule) }
  end

  it "lists Filtered emails by sender and sends one on to the LLM" do
    llm_setting
    stub_anthropic(anthropic_body(answer))
    digest = filtered(from: "Weekly Digest <digest@news.example>", subject: "Your week in tech", rule: "no_match",
                      body: "Ten links worth reading")
    filtered(from: "Weekly Digest <digest@news.example>", subject: "Last week in tech", rule: "no_match")
    filtered(from: "Glassdoor <noreply@glassdoor.example>", subject: "Jobs for you", rule: "noise_list")

    visit filtered_emails_path

    within(".sender", text: "digest@news.example") do
      expect(page).to have_text("Weekly Digest").and have_text("2 emails")
      expect(find(".filtered", text: "Your week in tech")).to have_text("No keyword matched")
    end
    expect(find(".sender", text: "noreply@glassdoor.example")).to have_text("Jobs for you").and have_text("Noise list")

    within(".filtered", text: "Your week in tech") { click_button "Check this email" }

    expect(page).to have_text("Fetching “Your week in tech” and sending it to the LLM")
    perform_enqueued_jobs(only: SendOnFilteredEmailJob)
    perform_enqueued_jobs(only: ExtractEmailJob)
    expect(digest.reload).to have_attributes(processing_state: "checked", relevant: false, prefilter_rule: "by_hand",
                                             raw_source: include("Ten links worth reading"))
    expect(digest.extractions.main.sole).to have_attributes(answer:)
    expect(anthropic_request_body.to_json).to include("Ten links worth reading")

    visit filtered_emails_path
    expect(page).to have_no_text("Your week in tech").and have_text("Last week in tech")
  end

  it "prompts the owner once, after an Inbox's backfill, to skim the filtered senders" do
    visit root_path
    expect(page).to have_no_text("Skim the filtered senders")

    filtered(from: "digest@news.example", subject: "Your week in tech", rule: "no_match")
    visit root_path
    expect(page).to have_text("The backfill of owner@fastmail.example is done. 1 email from 1 sender was filtered out")
    click_link "Skim the filtered senders"

    expect(page).to have_css("h1", text: "Filtered emails")
    visit root_path
    expect(page).to have_no_text("Skim the filtered senders")
  end

  it "lets the owner dismiss the prompt" do
    filtered(from: "digest@news.example", subject: "Your week in tech", rule: "no_match")

    visit root_path
    click_button "Dismiss"

    expect(page).to have_no_text("Skim the filtered senders")
    expect(inbox.reload.filtered_senders_prompted_at).to be_present
  end

  it "prompts again after a newly added Inbox's backfill, about its own mail, but not after a resume" do
    filtered(from: "digest@news.example", subject: "Your week in tech", rule: "no_match")
    visit root_path
    click_button "Dismiss"

    added = Inbox.create!(provider: :gmail, address: "owner@gmail.example", backfilled_at: Time.current)
    Email.create!(email_attributes(inbox: added, from_address: "alerts@jobs.example", processing_state: :filtered,
                                   prefilter_rule: "noise_list"))
    Email.create!(email_attributes(inbox: added, from_address: "alerts@jobs.example", processing_state: :filtered,
                                   prefilter_rule: "noise_list"))
    visit root_path
    expect(page).to have_text("The backfill of owner@gmail.example is done. 2 emails from 1 sender were filtered out")
    click_button "Dismiss"

    added.pause!
    added.resume!
    added.update!(backfilled_at: Time.current)
    visit root_path
    expect(page).to have_no_text("Skim the filtered senders")
  end
end
