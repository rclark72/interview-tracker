require "mail"

# The headers of one message, read defensively: real mail has broken addresses and dates, and
# none of that may stop a sync. Message-IDs keep their angle brackets.
class EmailHeaders
  FIELDS = %w[FROM TO CC SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES LIST-UNSUBSCRIBE PRECEDENCE].freeze

  def initialize(text)
    @text = text.to_s
    @mail = Mail.new(@text)
  end

  def message_id
    bracket(@mail.message_id)
  end

  def in_reply_to
    bracket(Array(@mail.in_reply_to).first)
  end

  def references
    Array(@mail.references).map { |id| bracket(id) }
  end

  # The first message of the thread as far as this message knows.
  def thread_root
    references.first || in_reply_to || message_id
  end

  UNKNOWN_SENDER = "unknown@sender.invalid".freeze

  # An unreadable From keeps its text as the name, under a stand-in address.
  def from
    addresses(:from).first || { address: UNKNOWN_SENDER, name: @mail[:from].to_s.scrub.presence }
  end

  def to = addresses(:to).map { |a| a[:address] }
  def cc = addresses(:cc).map { |a| a[:address] }

  def subject
    @mail.subject.to_s.scrub
  end

  def date
    value = @mail.date
    value.is_a?(DateTime) ? value : nil
  rescue StandardError
    nil
  end

  def bulk?
    @mail["List-Unsubscribe"].present? || @mail["Precedence"].to_s.strip.casecmp?("bulk")
  end

  # Stands in for a missing Message-ID, so the same message always gets the same one.
  def fallback_message_id
    "<missing-#{Digest::SHA256.hexdigest(@text)[0, 32]}@interview-tracker.invalid>"
  end

  private

  def bracket(id)
    id.present? ? "<#{id.to_s.delete('<>').strip}>" : nil
  end

  def addresses(name)
    field = @mail[name]
    return [] unless field.respond_to?(:addrs)

    field.addrs.filter_map do |addr|
      { address: addr.address.to_s.downcase, name: addr.display_name&.scrub } if addr.address.present?
    end
  rescue StandardError
    []
  end
end
