# What testing a saved key, password or client ID found. outcome names the cause; subject is what
# was tested (an Inbox provider, "brandfetch" or "apify"); server_said keeps the server's own words,
# and found the mailboxes a connected Inbox opened, or the USD an Apify key has left this month and
# its monthly limit. The owner-facing copy for each outcome is in KeyTestsHelper.
KeyTestResult = Data.define(:outcome, :subject, :server_said, :found) do
  def initialize(outcome:, subject:, server_said: nil, found: [])
    super
  end

  def ok? = %i[connected logos_work credit_left].include?(outcome)

  # Carried across the redirect after a test, in the flash.
  def to_flash = to_h.transform_keys(&:to_s).merge("outcome" => outcome.to_s)

  def self.from_flash(hash)
    return unless hash.is_a?(Hash)

    new(**hash.symbolize_keys.slice(*members).merge(outcome: hash["outcome"].to_sym))
  end
end
