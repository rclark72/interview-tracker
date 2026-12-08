require "rails_helper"

RSpec.describe EmailPreparer do
  def fixture(name)
    file_fixture("emails/#{name}.eml").read.gsub("\n", "\r\n")
  end

  def stored_email(name, **attributes)
    Email.create!(email_attributes(raw_source: fixture(name), **attributes))
  end

  # An Email of the "plain" fixture's thread: the first message, stored with or without its text.
  def thread_start(with_text: true)
    stored_email("plain", message_id: "<plain@acme.example>", thread_key: "<plain@acme.example>",
                          sent_at: Time.utc(2026, 12, 1, 15), raw_source: (fixture("plain") if with_text))
  end

  def reply(name = "reply_quoted", **attributes)
    stored_email(name, message_id: "<#{name}@home.example>", thread_key: "<plain@acme.example>",
                       sent_at: Time.utc(2026, 12, 1, 17), direction: :sent, **attributes)
  end

  def prepared_body(email)
    EmailPreparer.call(email).split("\nBody:\n", 2).last
  end

  it "prepares a plain text Email with its headers and saves it with the preparer version" do
    email = stored_email("plain")

    EmailPreparer.call(email)

    expect(email.reload.prepared_text).to eq(<<~TEXT.chomp)
      Inbox: owner@home.example
      From: Jo Smith <jo@acme.example>
      To: Robert Owner <owner@home.example>
      Cc: Sam Lee <sam@acme.example>, hr@acme.example
      Date: Tue, 1 Dec 2026 10:00 -05:00
      Subject: Interview at Acme

      Body:
      Hi Robert,

      Could you do a call on Thursday at 2pm? The role is here:
      https://jobs.acme.example/roles/123

      Thanks,
      Jo Smith
      Talent Partner, Acme
      +1 555 0100
    TEXT
    expect(email).to have_attributes(preparer_version: EmailPreparer::VERSION, prepared_text_cut: false)
  end

  it "needs the Email's source" do
    email = Email.create!(email_attributes)

    expect { EmailPreparer.call(email) }.to raise_error(ArgumentError, /source/)
  end

  it "hints at bulk mail" do
    expect(EmailPreparer.call(stored_email("bulk"))).to eq(<<~TEXT.chomp)
      Inbox: owner@home.example
      From: Jobs Weekly <alerts@jobsweekly.example>
      To: owner@home.example
      Date: Wed, 2 Dec 2026 08:00 +00:00
      Subject: 12 new roles for you
      Bulk mail: yes (List-Unsubscribe or Precedence: bulk is present)

      Body:
      New roles this week.
    TEXT
  end

  it "turns HTML into text, keeping links as text (url) with URLs cut to 200 characters" do
    expect(prepared_body(stored_email("html_only"))).to eq(<<~TEXT.chomp)
      Dear Robert,

      Thank you for applying to Senior Engineer (https://globex.example/roles/9).
      Please pick a slot: https://cal.example/globex

      - Step one: screen
      - Step two: onsite

      Finish your application (https://jobs.globex.example/apply?ref=#{"x" * 162})

      Kind regards,
      Globex Talent
    TEXT
  end

  it "uses the text part and lists attachments by name, type and size, leaving calendar invites to code" do
    expect(EmailPreparer.call(stored_email("attachments")).split("\n\n", 2).last).to eq(<<~TEXT.chomp)
      Attachments:
      - brief.pdf (application/pdf, 3 KB)
      - diagram.png (image/png, 512 bytes)

      Body:
      Please find the brief attached.

      Jo
    TEXT
  end

  it "keeps the first 12,000 characters of a long body, marks the cut and records it" do
    raw = "From: jo@acme.example\r\nSubject: Long\r\nDate: Fri, 4 Dec 2026 11:00:00 +0000\r\n\r\n#{"a" * 15_000}"
    email = Email.create!(email_attributes(raw_source: raw))

    expect(prepared_body(email)).to eq("#{"a" * 12_000}\n\n[cut: 3000 characters left out]")
    expect(email.reload.prepared_text_cut).to be(true)
  end

  describe "quoted replies" do
    it "are cut when every earlier message of the thread is stored with its text" do
      thread_start

      expect(prepared_body(reply)).to eq("Thursday at 2pm works for me.\n\nRobert")
    end

    it "stay when an earlier message of the thread is stored without its text" do
      thread_start(with_text: false)

      expect(prepared_body(reply)).to include("On Tue, Dec 1, 2026", "> Could you do a call on Thursday at 2pm?")
    end

    it "stay when the message they reply to was never stored" do
      expect(prepared_body(reply)).to include("> Could you do a call on Thursday at 2pm?")
    end

    it "are cut in Outlook's From:/Sent: form" do
      thread_start

      expect(prepared_body(reply("reply_outlook", direction: :incoming)))
        .to eq("Confirmed, I will send the invite.\n\nSam Lee | Engineering Manager")
    end

    it "are cut from Gmail's HTML quote block" do
      thread_start

      expect(prepared_body(reply("reply_gmail_html", direction: :incoming))).to eq("Great, see you Thursday.\n\nJo")
    end

    it "are never cut from a forwarded message" do
      thread_start

      expect(prepared_body(reply("forward"))).to eq(<<~TEXT.chomp)
        Look at this one.

        ---------- Forwarded message ---------
        From: Jo Smith <jo@acme.example>
        Date: Tue, Dec 1, 2026 at 10:00 AM
        Subject: Interview at Acme

        > Could you do a call on Thursday at 2pm?
      TEXT
    end
  end

  describe "thread summary" do
    def earlier(day, body: "Message of day #{day}.", **attributes)
      raw = "From: jo@acme.example\r\nSubject: Day #{day}\r\n\r\n#{body}"
      Email.create!(email_attributes(thread_key: "<plain@acme.example>", sent_at: Time.utc(2026, 11, day, 9),
                                     time_zone_offset: "+00:00", from_name: "Jo Smith", subject: "Day #{day}",
                                     raw_source: raw, **attributes))
    end

    it "shows the 5 most recent earlier messages, oldest first, and counts the older ones" do
      earlier(20)
      earlier(21)
      earlier(22, body: "#{"b" * 390} and then more than four hundred characters")
      earlier(23, from_address: "owner@home.example", from_name: "Robert Owner", direction: :sent,
                  body: "Yes, Thursday works.\r\n\r\nOn Mon, Nov 22, 2026 Jo wrote:\r\n> Does Thursday work?")
      earlier(24, raw_source: nil)
      earlier(25, processing_state: :filtered, prefilter_rule: "no_match", raw_source: nil)
      earlier(26)
      email = reply(sent_at: Time.utc(2026, 11, 27, 9))

      thread = EmailPreparer.call(email)[/^Thread:.*?(?=\n\n)/m]

      expect(thread).to eq(<<~TEXT.chomp)
        Thread: 7 earlier messages, the 2 oldest not shown
        - Sun, 22 Nov 2026 09:00 +00:00, Jo Smith <jo@acme.example>, theirs: #{"b" * 390} and then
        - Mon, 23 Nov 2026 09:00 +00:00, Robert Owner <owner@home.example>, owner's: Yes, Thursday works.
        - Tue, 24 Nov 2026 09:00 +00:00, Jo Smith <jo@acme.example>, theirs, text not stored, subject: Day 24
        - Wed, 25 Nov 2026 09:00 +00:00, Jo Smith <jo@acme.example>, theirs, filtered, subject: Day 25
        - Thu, 26 Nov 2026 09:00 +00:00, Jo Smith <jo@acme.example>, theirs: Message of day 26.
      TEXT
    end

    it "is left out when the Email starts its thread" do
      expect(EmailPreparer.call(stored_email("plain"))).not_to include("Thread:")
    end
  end
end
