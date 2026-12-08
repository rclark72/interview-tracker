class ExtractionApplier
  # Applies the Interviews one entry of an answer names to its Opportunity (release one spec,
  # sections 8 and 9), alongside code's reading of the Email's calendar invites.
  #
  # - An invite wins over the LLM for the time, the people, reschedules and cancellations. An
  #   invite whose UID an Interview of this Opportunity already has is that Interview, whatever the
  #   LLM said; a later SEQUENCE moves it, and an earlier one is ignored.
  # - Otherwise the LLM names an open Interview, or "new". A new firm time moves the same
  #   Interview. With no invite, an Interview with no firm time is proposed.
  # - A low-confidence reading raises a Flag on the Interview.
  class Interviews
    Reading = Data.define(:item, :invite)

    def initialize(opportunity, email:, people:, flag:)
      @opportunity = opportunity
      @email = email
      @people = people
      @flag = flag
    end

    # items: the entry's interviews. invites: the Email's invites not yet used by another entry;
    # the ones used here are removed from it. An invite no Interview has seen yet goes to the next
    # item without one; any left over become Interviews here only with claim_unknown, given when the
    # answer has a single entry so the invite can belong to no other Opportunity.
    def apply!(items, invites, claim_unknown:)
      readings(items, invites, claim_unknown:).filter_map { |interview, reading| apply_reading(interview, reading) }
    end

    private

    # Pairs each item and invite with the Interview it is about (nil for a new one).
    def readings(items, invites, claim_unknown:)
      known = @opportunity.interviews.where.not(calendar_uid: nil).index_by(&:calendar_uid)
      by_uid = invites.select { known.key?(_1.uid) }.index_by(&:uid)
      invites.reject! { by_uid.key?(_1.uid) }

      pairs = items.map do |item|
        interview = @opportunity.interviews.open_status.find_by(id: item["id"]) unless item["id"] == "new"
        invite = by_uid.delete(interview.calendar_uid) if interview&.calendar_uid
        # Else an invite no Interview has seen, else one that names a known Interview: the
        # invite's UID wins over the reading's choice.
        invite ||= invites.shift || (by_uid.delete(by_uid.keys.first) if interview.nil?)
        invite_interview = known[invite.uid] if invite
        [ invite_interview || interview, Reading.new(item:, invite:) ]
      end
      pairs += by_uid.map { |uid, invite| [ known[uid], Reading.new(item: nil, invite:) ] }
      pairs += invites.slice!(0..).map { [ nil, Reading.new(item: nil, invite: _1) ] } if claim_unknown
      pairs
    end

    def apply_reading(interview, reading)
      item, invite = reading.item, reading.invite
      return if invite && interview&.calendar_sequence && invite.sequence < interview.calendar_sequence

      created = interview.nil?
      interview ||= @opportunity.interviews.build(kind: item&.dig("kind") || "other", status: "proposed")
      interview.kind = item["kind"] if item && interview.other? && item["kind"]
      invite ? read_invite(interview, invite, item) : read_item(interview, item)
      interview.save!
      add_people(interview, item, invite)
      if item&.dig("confidence") == "low"
        @flag.call(interview, :low_confidence, change: created ? :created : :matched)
      end
      interview
    end

    def read_invite(interview, invite, item)
      interview.calendar_uid = invite.uid
      interview.calendar_sequence = invite.sequence
      if invite.cancellation?
        interview.status = "cancelled"
        interview.starts_at ||= invite.starts_at
      elsif invite.starts_at
        interview.status = "scheduled"
        interview.starts_at = invite.starts_at
      end
      interview.time_zone = invite.time_zone if invite.time_zone
      interview.duration_minutes = invite.duration_minutes || positive(item&.dig("duration_minutes")) || interview.duration_minutes
    end

    # No invite. A firm time schedules or moves it; without one it stays as it is, or is proposed.
    def read_item(interview, item)
      starts_at = parse_time(item["starts_at"])
      zone = item["time_zone"].presence if ActiveSupport::TimeZone[item["time_zone"].to_s]
      case item["status"]
      when "cancelled"
        interview.status = "cancelled"
      when "done"
        interview.starts_at ||= starts_at
        interview.status = "done" if interview.starts_at
      else
        if starts_at && item["status"] == "scheduled"
          interview.status = "scheduled"
          interview.starts_at = starts_at
        end
      end
      interview.time_zone = zone if zone && interview.starts_at
      interview.time_zone = nil if interview.proposed?
      interview.duration_minutes = positive(item["duration_minutes"]) || interview.duration_minutes
    end

    # With an invite its attendees are the Interview's people; without, the names the Email gives
    # are added to them.
    def add_people(interview, item, invite)
      if invite && invite.attendees.any?
        interview.contacts = invite.attendees.filter_map { @people.interviewer!(name: _1[:name], address: _1[:address]) }.uniq
      else
        Array(item&.dig("people")).each do |name|
          contact = @people.interviewer!(name:)
          interview.contacts << contact if contact && !interview.contacts.include?(contact)
        end
      end
    end

    def positive(minutes)
      minutes if minutes.is_a?(Integer) && minutes.positive?
    end

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError
      nil
    end
  end
end
