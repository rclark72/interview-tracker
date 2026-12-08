# Turns a calendar TZID into a zone name the app knows. Google sends IANA names; Outlook sends
# Windows names. An unknown name gives nil: the start time is still right, from the invite's
# own VTIMEZONE, only the zone's name is lost.
module CalendarTimeZone
  # The Windows zones an invite to an owner in North America or Europe is most likely to carry.
  WINDOWS = {
    "Hawaiian Standard Time" => "Pacific/Honolulu",
    "Alaskan Standard Time" => "America/Anchorage",
    "Pacific Standard Time" => "America/Los_Angeles",
    "Mountain Standard Time" => "America/Denver",
    "US Mountain Standard Time" => "America/Phoenix",
    "Central Standard Time" => "America/Chicago",
    "Eastern Standard Time" => "America/New_York",
    "Atlantic Standard Time" => "America/Halifax",
    "GMT Standard Time" => "Europe/London",
    "Greenwich Standard Time" => "Atlantic/Reykjavik",
    "W. Europe Standard Time" => "Europe/Berlin",
    "Romance Standard Time" => "Europe/Paris",
    "Central Europe Standard Time" => "Europe/Budapest",
    "Central European Standard Time" => "Europe/Warsaw",
    "E. Europe Standard Time" => "Europe/Chisinau",
    "FLE Standard Time" => "Europe/Kiev",
    "India Standard Time" => "Asia/Kolkata",
    "Singapore Standard Time" => "Asia/Singapore",
    "Tokyo Standard Time" => "Asia/Tokyo",
    "AUS Eastern Standard Time" => "Australia/Sydney",
    "UTC" => "Etc/UTC"
  }.freeze

  def self.name_for(tzid)
    name = Array(tzid).first.to_s.strip.delete_prefix("/")
    return if name.blank?

    candidate = WINDOWS.fetch(name, name)
    candidate if ActiveSupport::TimeZone[candidate]
  end
end
