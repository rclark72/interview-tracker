require "icalendar"

# One calendar invite read by code from an Email: a text/calendar part or an .ics attachment.
# The extraction call is given it, and the applier trusts it over the LLM for the time, the
# people, reschedules and cancellations. A reschedule keeps the UID and raises the SEQUENCE.
class CalendarInvite < Data.define(:uid, :method, :sequence, :starts_at, :time_zone, :duration_minutes,
                                   :status, :organizer, :attendees, :summary)
  CALENDAR_TYPES = %w[text/calendar application/ics].freeze

  # Every invite in a raw message, once each. Unreadable calendars are skipped, never raised.
  def self.read(raw_source)
    mail = Mail.new(raw_source.to_s)
    parts = mail.multipart? ? mail.all_parts : [ mail ]
    parts.select { |part| calendar_part?(part) }
         .flat_map { |part| from_ics(part.decoded) }
         .uniq { |invite| [ invite.uid, invite.sequence ] }
  end

  def self.from_ics(text)
    Icalendar::Calendar.parse(text.to_s).flat_map do |calendar|
      calendar.events.filter_map { |event| from_event(event, calendar.ip_method) }
    end
  rescue StandardError
    []
  end

  def self.calendar_part?(part)
    CALENDAR_TYPES.include?(part.mime_type.to_s.downcase) ||
      part.filename.to_s.downcase.end_with?(".ics")
  end

  def self.from_event(event, method)
    return if event.uid.blank?

    start = event.dtstart
    new(
      uid: event.uid.to_s,
      method: method.to_s.upcase.presence || "REQUEST",
      sequence: event.sequence.to_i,
      starts_at: start&.to_time&.utc,
      time_zone: CalendarTimeZone.name_for(start&.ical_params&.[]("tzid")),
      duration_minutes: duration_minutes(event),
      status: event.status.to_s.upcase.presence,
      organizer: person(event.organizer),
      attendees: Array(event.attendee).filter_map { |attendee| person(attendee) },
      summary: event.summary&.to_s
    )
  end

  def self.duration_minutes(event)
    seconds =
      if event.dtstart && event.dtend
        event.dtend.to_time - event.dtstart.to_time
      elsif event.duration
        d = event.duration
        (((d.weeks * 7 + d.days) * 24 + d.hours) * 60 + d.minutes) * 60 + d.seconds
      end
    (seconds / 60).round if seconds&.positive?
  end

  def self.person(value)
    return if value.blank?

    address = value.to_s.sub(/\Amailto:/i, "").strip.downcase
    return if address.blank?

    { name: Array(value.ical_params["cn"]).first.presence, address: }
  end

  private_class_method :from_event, :duration_minutes, :person, :calendar_part?

  def cancellation? = method == "CANCEL" || status == "CANCELLED"
  def request? = method == "REQUEST" && !cancellation?

  # The start time in the invite's own zone, when its name is known.
  def local_starts_at
    return unless starts_at

    time_zone ? starts_at.in_time_zone(time_zone) : starts_at
  end

  # True when this invite replaces an earlier reading of the same event.
  def supersedes?(other)
    uid == other.uid && sequence > other.sequence
  end
end
