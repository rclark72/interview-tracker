# The owner-facing copy for each key test outcome, word for word from issue #113 and
# docs/onboarding-spec.md section 5: the sentence, the fix with its deep link, and whether it ends
# "Saved anyway". Every failure but an unreadable password ends with it: that password was saved
# before, not by this attempt, and needs entering again.
module KeyTestsHelper
  KeyTestCopy = Data.define(:message, :fix_label, :fix_url, :saved_anyway)

  SAVED_ANYWAY = "Saved anyway, so you can Test again without pasting it.".freeze
  GMAIL_REFUSED = "Gmail refused the login. Most likely the app password was mistyped or has been cancelled.".freeze
  # x-bf-error reasons in the owner's words; any other reason is shown as it came.
  BRANDFETCH_REASONS = {
    "client_id_required" => "no client id",
    "client_id_invalid_signature" => "invalid client id",
    "hotlink_blocked" => "hotlinking blocked",
    "quota_exceeded" => "quota exceeded"
  }.freeze
  BRANDFETCH_FIX = [ "Open Brandfetch", "https://developers.brandfetch.com/register" ].freeze

  def key_test_copy(result)
    name = result.subject == "brandfetch" ? "Brandfetch" : Inbox::PROVIDER_NAMES.fetch(result.subject)
    message, fix = key_test_message(result, name)
    KeyTestCopy.new(message:, fix_label: fix&.first, fix_url: fix&.last,
                    saved_anyway: !result.ok? && result.outcome != :password_unreadable)
  end

  private

  def key_test_message(result, name)
    case result.outcome
    when :connected then [ "Connected. Found #{result.found.map { mailbox_name(_1) }.to_sentence}." ]
    when :refused_gmail then [ GMAIL_REFUSED, app_password_fix(result.subject) ]
    when :refused_ask_admin
      [ "#{GMAIL_REFUSED} If this is a work or school account, your Google admin may block app passwords: " \
        "ask them, or use another Inbox.", app_password_fix(result.subject) ]
    when :refused_basic_plan
      [ "Fastmail refused the login. Check you pasted the app password, not your Fastmail password. " \
        "Basic plans can't do this: upgrade, or use another Inbox.", app_password_fix(result.subject) ]
    when :refused_app_password
      [ "#{name} refused the login. Check you pasted an app password, not your usual password.", app_password_fix(result.subject) ]
    when :password_unreadable
      [ "The saved app password can't be read, because the encryption keys changed. Enter it again.", app_password_fix(result.subject) ]
    when :no_network then [ "Couldn't reach #{name}. Check this computer is online, then Test again." ]
    when :logos_work then [ "Logos work." ]
    when :rejected
      reason = BRANDFETCH_REASONS.fetch(result.server_said, result.server_said)
      [ "Brandfetch rejected this client ID (#{reason}). Copy it again from the Brandfetch dashboard.", BRANDFETCH_FIX ]
    end
  end

  # Where to make a new app password; Proton's Bridge makes its own. Other IMAP server has no page.
  def app_password_fix(provider)
    url = Inbox::PROVIDERS.fetch(provider)[:app_password_url] or return
    label = { "gmail" => "Open App passwords", "proton" => "How Bridge works" }
              .fetch(provider) { "Create an app password for #{Inbox::PROVIDER_NAMES.fetch(provider)}" }
    [ label, url ]
  end

  # "[Gmail]/All Mail" as "All Mail", "INBOX" as "Inbox".
  def mailbox_name(mailbox) = mailbox == "INBOX" ? "Inbox" : mailbox.split("/").last
end
