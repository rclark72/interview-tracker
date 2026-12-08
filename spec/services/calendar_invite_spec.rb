require "rails_helper"

RSpec.describe CalendarInvite do
  describe ".read" do
    it "reads a new invite from a text/calendar part" do
      invites = described_class.read(mail_with_calendar_part(ics))

      expect(invites.size).to eq(1)
      invite = invites.first
      expect(invite.uid).to eq("interview-1@acme.example")
      expect(invite).to be_request
      expect(invite).not_to be_cancellation
      expect(invite.sequence).to eq(0)
      expect(invite.starts_at).to eq(Time.utc(2026, 12, 15, 18, 0))
      expect(invite.time_zone).to eq("America/Los_Angeles")
      expect(invite.duration_minutes).to eq(45)
      expect(invite.organizer).to eq(name: "Jo Recruiter", address: "jo@acme.example")
      expect(invite.attendees).to eq([
        { name: "Owner", address: "owner@home.example" },
        { name: "Sam, Engineer", address: "sam@acme.example" }
      ])
    end

    it "reads an invite sent only as an .ics attachment" do
      invites = described_class.read(mail_with_ics_attachment(ics))

      expect(invites.map(&:uid)).to eq([ "interview-1@acme.example" ])
    end

    it "reads a reschedule as the same UID with a higher SEQUENCE and the new time" do
      first = described_class.read(mail_with_calendar_part(ics)).first
      moved = described_class.read(mail_with_calendar_part(ics(
        sequence: 1,
        dtstart: "DTSTART;TZID=America/Los_Angeles:20261216T140000",
        dtend: "DTEND;TZID=America/Los_Angeles:20261216T150000"
      ))).first

      expect(moved.uid).to eq(first.uid)
      expect(moved.starts_at).to eq(Time.utc(2026, 12, 16, 22, 0))
      expect(moved.duration_minutes).to eq(60)
      expect(moved.supersedes?(first)).to be(true)
      expect(first.supersedes?(moved)).to be(false)
    end

    it "reads a cancellation" do
      invite = described_class.read(mail_with_calendar_part(ics(method: "CANCEL", sequence: 2), method: "CANCEL")).first

      expect(invite).to be_cancellation
      expect(invite).not_to be_request
      expect(invite.uid).to eq("interview-1@acme.example")
    end

    it "treats a cancelled event as a cancellation even when the calendar says REQUEST" do
      invite = described_class.read(mail_with_calendar_part(ics(sequence: 1, extra: [ "STATUS:CANCELLED" ]))).first

      expect(invite).to be_cancellation
    end

    context "when the invite's zone differs from the owner's" do
      around { |example| Time.use_zone("Pacific Time (US & Canada)") { example.run } }

      it "keeps the invite's zone and the right moment" do
        invite = described_class.read(mail_with_calendar_part(ics(
          dtstart: "DTSTART;TZID=America/New_York:20261215T100000",
          dtend: "DTEND;TZID=America/New_York:20261215T103000"
        ))).first

        expect(invite.starts_at).to eq(Time.utc(2026, 12, 15, 15, 0))
        expect(invite.time_zone).to eq("America/New_York")
        expect(invite.local_starts_at.strftime("%H:%M %Z")).to eq("10:00 EST")
        expect(invite.starts_at.in_time_zone.strftime("%H:%M")).to eq("07:00")
      end

      it "reads an Outlook invite with a Windows zone name and its own VTIMEZONE" do
        invite = described_class.read(mail_with_ics_attachment(ics(
          timezone: london_vtimezone(tzid: "GMT Standard Time"),
          dtstart: "DTSTART;TZID=GMT Standard Time:20260715T100000",
          dtend: "DTEND;TZID=GMT Standard Time:20260715T110000"
        ))).first

        expect(invite.starts_at).to eq(Time.utc(2026, 7, 15, 9, 0))
        expect(invite.time_zone).to eq("Europe/London")
      end

      it "keeps the right moment when the zone's name is unknown" do
        invite = described_class.read(mail_with_ics_attachment(ics(
          timezone: london_vtimezone(tzid: "Customized Time Zone"),
          dtstart: "DTSTART;TZID=Customized Time Zone:20260715T100000",
          dtend: "DTEND;TZID=Customized Time Zone:20260715T110000"
        ))).first

        expect(invite.starts_at).to eq(Time.utc(2026, 7, 15, 9, 0))
        expect(invite.time_zone).to be_nil
      end

      it "reads a start given in UTC" do
        invite = described_class.read(mail_with_calendar_part(ics(
          dtstart: "DTSTART:20261215T180000Z", dtend: nil, extra: [ "DURATION:PT1H30M" ]
        ))).first

        expect(invite.starts_at).to eq(Time.utc(2026, 12, 15, 18, 0))
        expect(invite.duration_minutes).to eq(90)
      end
    end

    it "reads nothing from mail without an invite or with a broken one" do
      plain = Mail.new { body "Hello" }.to_s

      expect(described_class.read(plain)).to eq([])
      expect(described_class.read(mail_with_ics_attachment("BEGIN:VCALENDAR\r\nnonsense"))).to eq([])
    end

    it "reads an invite once when it is both a part and an attachment" do
      message = Mail.new(mail_with_calendar_part(ics))
      message.attachments["invite.ics"] = { mime_type: "application/ics", content: ics }

      expect(described_class.read(message.to_s).size).to eq(1)
    end
  end
end
