require "rails_helper"

# The poll: read every Inbox that can be read, prefilter what arrived, fetch the bodies that are
# needed, then hand over to extraction. The first run is the 2-month backfill.
RSpec.describe SyncInboxesJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:imap) { FakeImap.new }
  let!(:inbox) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "secret") }

  before do
    # Nothing is read until setup finishes (spec/requests/setup_finish_spec.rb).
    Setting.current.update!(setup_finished_at: Time.current)
    allow(Imap::Session).to receive(:open) { |_inbox, &block| block.call(imap) }
  end

  def deliver(message_id, mailbox: "INBOX", body: "Hello", at: Time.utc(2026, 12, 1, 10), **header)
    head = mail_header(message_id:, date: at.rfc2822, **header)
    imap.deliver(mailbox, header: head, raw: head + body, at:)
  end

  def email(message_id) = Email.find_by!(message_id:)

  def poll(at: Time.utc(2026, 12, 8, 12))
    travel_to(at) { described_class.perform_now }
  end

  it "backfills two months, then polls for new mail, leaving each Email in the right state" do
    deliver("<old@acme>", at: Time.utc(2026, 9, 1), subject: "Interview next week?")
    deliver("<call@acme>", from: "jo@acme.example", subject: "Interview next week?", body: "Are you free Tuesday?")
    deliver("<sale@shop>", from: "news@shop.example", subject: "Winter sale", body: "50% off")
    deliver("<apply@gh>", from: "no-reply@greenhouse.io", subject: "Thanks for applying", body: "We got it")
    deliver("<mine@x>", mailbox: "Sent", from: "owner@fastmail.example", to: "pat@friend.example",
                        subject: "Dinner?", body: "Saturday?")

    poll

    expect(Email.pluck(:message_id)).to contain_exactly("<call@acme>", "<sale@shop>", "<apply@gh>", "<mine@x>")
    expect(email("<call@acme>")).to have_attributes(processing_state: "unprocessed", prefilter_rule: "keyword",
                                                    raw_source: include("Are you free Tuesday?"))
    expect(email("<sale@shop>")).to have_attributes(processing_state: "filtered", prefilter_rule: "no_match", raw_source: nil)
    expect(email("<apply@gh>")).to have_attributes(processing_state: "unprocessed", prefilter_rule: "ats_host",
                                                   raw_source: include("We got it"))
    # Sent mail in a thread no Opportunity links to keeps its headers only.
    expect(email("<mine@x>")).to have_attributes(direction: "sent", prefilter_rule: nil, raw_source: nil)
    expect(inbox.reload).to have_attributes(status: "connected", backfilled_at: Time.utc(2026, 12, 8, 12), syncing_since: nil)
    expect(ExtractUnprocessedEmailsJob).to have_been_enqueued

    # Extraction links the recruiter's thread to an Opportunity; then the owner replies, and more mail arrives.
    Opportunity.start!.opportunity_emails.create!(email: email("<call@acme>"))
    deliver("<reply@x>", mailbox: "Sent", from: "owner@fastmail.example", to: "jo@acme.example",
                         subject: "Re: Interview next week?", in_reply_to: "<call@acme>", references: "<call@acme>",
                         body: "Tuesday works", at: Time.utc(2026, 12, 8, 13))
    deliver("<offer@acme>", from: "jo@acme.example", subject: "Next steps", body: "We'd like to make an offer",
                            at: Time.utc(2026, 12, 8, 13))
    deliver("<promo@shop>", from: "news@shop.example", subject: "Last chance", at: Time.utc(2026, 12, 8, 13))
    imap.calls.clear

    poll(at: Time.utc(2026, 12, 8, 13, 15))

    expect(imap.calls).not_to include([ :uid_search, include("SINCE") ])
    expect(email("<reply@x>")).to have_attributes(direction: "sent", raw_source: include("Tuesday works"))
    expect(email("<offer@acme>")).to have_attributes(processing_state: "unprocessed", prefilter_rule: "keyword",
                                                     raw_source: include("make an offer"))
    expect(email("<promo@shop>")).to have_attributes(processing_state: "filtered", raw_source: nil)
    expect(email("<mine@x>").raw_source).to be_nil
    expect(Email.count).to eq(7)
    # The backfill time is kept from the first run.
    expect(inbox.reload.backfilled_at).to eq(Time.utc(2026, 12, 8, 12))
  end

  describe "Follow-ups" do
    let(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }
    let(:opportunity) { Opportunity.start!(stage: :interviewing, company: acme) }

    def ask(message_id, kind:, due_on:)
      deliver(message_id, from: "jo@acme.example", subject: "Interview next week?", at: Time.utc(2026, 12, 2, 9))
      poll(at: Time.utc(2026, 12, 2, 10))
      opportunity.opportunity_emails.create!(email: email(message_id))
      opportunity.follow_ups.create!(kind:, what: "Answer Jo", due_on:, source: :email, email: email(message_id))
    end

    it "closes a Reply owed from the owner's sent mail once the poll has read it" do
      reply_owed = ask("<call@acme>", kind: :reply_owed, due_on: Date.new(2026, 12, 3))
      deliver("<reply@x>", mailbox: "Sent", from: "owner@fastmail.example", to: "jo@acme.example",
                           in_reply_to: "<call@acme>", references: "<call@acme>", at: Time.utc(2026, 12, 3, 9))

      poll

      expect(reply_owed.reload).to have_attributes(state: "done", closed_by_email: email("<reply@x>"))
    end

    it "fetches the text of sent mail to the Company while a Deadline is open, for the sent-mail call" do
      ask("<task@acme>", kind: :deadline, due_on: Date.new(2026, 12, 10))
      deliver("<done@x>", mailbox: "Sent", from: "owner@fastmail.example", to: "jo@acme.example",
                          subject: "My take-home", body: "Attached", at: Time.utc(2026, 12, 7, 9))
      deliver("<chat@x>", mailbox: "Sent", from: "owner@fastmail.example", to: "pat@friend.example",
                          subject: "Dinner", at: Time.utc(2026, 12, 7, 9))

      poll

      expect(email("<done@x>").raw_source).to include("Attached")
      expect(email("<chat@x>").raw_source).to be_nil
    end
  end

  describe "the Quiet period" do
    def screen_call(message_id, at:)
      deliver(message_id, from: "Jo Smith <jo@acme.example>", subject: "Interview at Acme", at:,
                          body: "Could you do a call on Thursday at 2pm?")
    end

    def extract(at:)
      travel_to(at) do
        perform_enqueued_jobs(only: ExtractUnprocessedEmailsJob)
        perform_enqueued_jobs(only: ExtractEmailJob)
      end
    end

    it "moves an Opportunity whose Quiet period ran out to Ghosted, with a Flag" do
      inbox.update!(backfilled_at: Time.utc(2026, 10, 1))
      opportunity = Opportunity.start!(stage: :offer, at: Time.utc(2026, 11, 20))

      poll

      expect(opportunity.reload.stage).to eq("ghosted")
      expect(Flag.sole).to have_attributes(record: opportunity, reason: "quiet_period")
    end

    it "ghosts an Opportunity that went quiet in the backfill without a Flag, after the real sync and extraction" do
      llm_setting
      stub_anthropic(recorded_answer("anthropic_acme_screen", candidate: "new"))
      screen_call("<screen@acme>", at: Time.utc(2026, 10, 20, 9))

      poll(at: Time.utc(2026, 12, 8, 12))
      extract(at: Time.utc(2026, 12, 8, 12, 5))
      opportunity = email("<screen@acme>").opportunities.sole
      expect(opportunity.follow_ups.sole).to have_attributes(kind: "reply_owed", closed_reason: "stale_backfill")
      poll(at: Time.utc(2026, 12, 8, 12, 15))

      expect(opportunity.reload.stage).to eq("ghosted")
      expect(opportunity.stage_changes.last).to have_attributes(cause: "quiet_period", changed_at: Time.utc(2026, 11, 3, 9))
      expect(Flag.where(reason: "quiet_period")).to be_none
    end

    it "doesn't ghost an Opportunity over mail the poll just read that extraction hasn't seen yet" do
      llm_setting
      inbox.update!(backfilled_at: Time.utc(2026, 10, 1))
      opportunity = Opportunity.start!(stage: :offer, at: Time.utc(2026, 11, 28, 12, 12))
      screen_call("<again@acme>", at: Time.utc(2026, 12, 8, 12, 10))

      poll(at: Time.utc(2026, 12, 8, 12, 15))

      expect(opportunity.reload.stage).to eq("offer")
      expect(Flag.count).to eq(0)
    end
  end

  it "leaves Emails that passed waiting unprocessed while there is no LLM key" do
    deliver("<call@acme>", subject: "Interview next week?")

    poll
    perform_enqueued_jobs(only: ExtractUnprocessedEmailsJob)

    expect(email("<call@acme>")).to have_attributes(processing_state: "unprocessed", raw_source: be_present)
    expect(enqueued_jobs.map { _1["job_class"] }).not_to include("ExtractEmailJob")
  end

  it "skips a failing Inbox and reads the rest" do
    gmail = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "old")
    gmail.failing!("Invalid credentials")
    deliver("<call@acme>", subject: "Interview next week?")
    read = []
    allow(Imap::Session).to receive(:open) { |box, &block| read << box.address; block.call(imap) }

    poll

    expect(read.uniq).to eq([ "owner@fastmail.example" ])
    expect(gmail.reload).to have_attributes(status: "failing", backfilled_at: nil)
  end

  it "marks an Inbox failing when its login is refused, and doesn't call the backfill done" do
    refusing = FakeImap.new(refuse_login: "Invalid credentials")
    allow(Imap::Session).to receive(:open).and_call_original
    allow(Imap::Session).to receive(:connect).and_return(refusing)

    poll

    expect(inbox.reload).to have_attributes(status: "failing", last_error: "Invalid credentials", backfilled_at: nil,
                                            syncing_since: nil)
  end

  it "keeps a network error for the next poll, leaving the Inbox to be read again" do
    allow(Imap::Session).to receive(:open).and_raise(Errno::ECONNRESET)

    poll

    expect(inbox.reload).to have_attributes(status: "not_set_up", backfilled_at: nil, syncing_since: nil)
    expect(inbox.last_error).to include("Connection reset")
    expect(Inbox.pollable).to include(inbox)
  end

  it "doesn't read an Inbox another poll is reading" do
    inbox.update!(syncing_since: 2.minutes.ago)

    described_class.perform_now

    expect(imap.calls).to be_empty
  end

  it "reads an Inbox whose last poll died part-way" do
    inbox.update!(syncing_since: 2.hours.ago)

    described_class.perform_now

    expect(imap.commands).to include(:examine)
  end

  # The Demo only starts before setup finishes, when nothing is read anyway; this checks the
  # Demo's own guard (Demo.allows?(:sync)) should the two ever meet.
  it "reads nothing while the Demo runs" do
    allow(Demo).to receive(:running?).and_return(true)

    described_class.perform_now

    expect(Imap::Session).not_to have_received(:open)
    expect(ExtractUnprocessedEmailsJob).not_to have_been_enqueued
  end
end
