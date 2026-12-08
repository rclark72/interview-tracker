# Builds mail carrying a calendar invite, the way Google Calendar and Outlook send them.
module CalendarInviteSpecHelpers
  def ics(uid: "interview-1@acme.example", method: "REQUEST", sequence: 0,
          dtstart: "DTSTART;TZID=America/Los_Angeles:20261215T100000",
          dtend: "DTEND;TZID=America/Los_Angeles:20261215T104500", extra: [], timezone: nil)
    [
      "BEGIN:VCALENDAR", "PRODID:-//Spec//EN", "VERSION:2.0", "METHOD:#{method}",
      *timezone,
      "BEGIN:VEVENT",
      "UID:#{uid}",
      "SEQUENCE:#{sequence}",
      dtstart,
      *dtend,
      "SUMMARY:Acme phone screen",
      "ORGANIZER;CN=Jo Recruiter:mailto:jo@acme.example",
      "ATTENDEE;ROLE=REQ-PARTICIPANT;CN=Owner:mailto:owner@home.example",
      "ATTENDEE;ROLE=REQ-PARTICIPANT;CN=\"Sam, Engineer\":mailto:Sam@Acme.example",
      *extra,
      "END:VEVENT", "END:VCALENDAR", ""
    ].join("\r\n")
  end

  # Outlook's VTIMEZONE for UK time, under whatever name the sender's Exchange gave it.
  def london_vtimezone(tzid:)
    [
      "BEGIN:VTIMEZONE", "TZID:#{tzid}",
      "BEGIN:STANDARD", "DTSTART:16010101T020000", "TZOFFSETFROM:+0100", "TZOFFSETTO:+0000",
      "RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10", "END:STANDARD",
      "BEGIN:DAYLIGHT", "DTSTART:16010101T010000", "TZOFFSETFROM:+0000", "TZOFFSETTO:+0100",
      "RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3", "END:DAYLIGHT",
      "END:VTIMEZONE"
    ]
  end

  # A message with a text/calendar part beside its text, as Google Calendar sends it.
  def mail_with_calendar_part(calendar, method: "REQUEST")
    message = Mail.new do
      from "jo@acme.example"
      to "owner@home.example"
      subject "Invitation: Acme phone screen"
      text_part { body "You are invited." }
    end
    message.add_part(Mail::Part.new(content_type: "text/calendar; charset=UTF-8; method=#{method}", body: calendar))
    message.to_s
  end

  # A message with the invite only as an .ics attachment.
  def mail_with_ics_attachment(calendar)
    message = Mail.new do
      from "jo@acme.example"
      to "owner@home.example"
      subject "Acme phone screen"
      body "See the attached invite."
    end
    message.attachments["invite.ics"] = { mime_type: "application/ics", content: calendar }
    message.to_s
  end
end

RSpec.configure { |config| config.include CalendarInviteSpecHelpers }
