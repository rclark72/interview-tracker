class Prefilter
  # What the rules need beyond an Email's headers, read from its mailbox on first use. The
  # calendar check reads only the MIME structure. Reading the text fetches the source, which is
  # kept on the Email; the prefilter drops it again if the Email ends up filtered.
  class ServerContent
    CALENDAR_TYPES = [ %w[TEXT CALENDAR], %w[APPLICATION ICS] ].freeze

    def initialize(box, email)
      @box = box
      @email = email
    end

    def calendar_invite?
      return Prefilter.calendar_part?(Mail.new(@email.raw_source)) if @email.raw_source?

      structure = uid && @box.structure(uid)
      structure ? calendar_structure?(structure) : false
    end

    def text
      fetch_source unless @email.raw_source?
      @email.raw_source? ? Prefilter.text_of(@email.raw_source) : ""
    end

    private

    def uid
      return @uid if defined?(@uid)

      @uid = @box.current_uid(uid: @email.uid, uidvalidity: @email.uidvalidity, message_id: @email.message_id)
    end

    def fetch_source
      raw = uid && @box.raw(uid)
      return unless raw

      @email.assign_attributes(raw_source: raw.to_s.dup.force_encoding(Encoding::UTF_8).scrub,
                               uidvalidity: @box.uidvalidity, uid:)
    end

    def calendar_structure?(part)
      return part.parts.any? { calendar_structure?(_1) } if part.multipart?

      CALENDAR_TYPES.include?([ part.media_type.to_s.upcase, part.subtype.to_s.upcase ]) ||
        ics_name?(part.disposition&.param&.dig("FILENAME")) || ics_name?(part.param&.dig("NAME"))
    end

    def ics_name?(name)
      name.to_s.downcase.end_with?(".ics")
    end
  end
end
