# What testing a saved key, password or client ID found, shown below its fields in Settings.
# outcome names the cause for code and specs; message is the owner-facing sentence. Every failure
# names its fix with a deep link (fix_label, fix_url) and, since the key was saved before it was
# tested, ends with SAVED_ANYWAY. server_said keeps the server's own words, shown in small type.
# for_form is the id of the form the result shows under.
KeyTestResult = Data.define(:outcome, :ok, :message, :server_said, :fix_label, :fix_url, :saved_anyway, :for_form) do
  self::SAVED_ANYWAY = "Saved anyway, so you can Test again without pasting it.".freeze

  def initialize(outcome:, ok:, message:, server_said: nil, fix_label: nil, fix_url: nil, saved_anyway: !ok, for_form: nil)
    super
  end

  def ok? = ok

  # Carried across the redirect after a test, in the flash.
  def to_flash = to_h.transform_keys(&:to_s).merge("outcome" => outcome.to_s)

  def self.from_flash(hash)
    return unless hash.is_a?(Hash)

    new(**hash.symbolize_keys.slice(*members).merge(outcome: hash["outcome"].to_sym))
  end
end
