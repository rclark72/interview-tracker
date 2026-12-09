# The owner-facing copy for each key test outcome, word for word from issue #113 and
# docs/onboarding-spec.md section 5 (the Apify key's from docs/contact-profiles-spec.md section 3):
# the sentence, the fix with its deep link, and whether it ends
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
  # What was tested, by subject, besides an Inbox provider.
  SUBJECT_NAMES = { "brandfetch" => "Brandfetch", "apify" => "Apify" }.freeze

  def key_test_copy(result)
    name = SUBJECT_NAMES.fetch(result.subject) { Inbox::PROVIDER_NAMES.fetch(result.subject) }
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
    when :no_network
      if result.server_answered
        [ "#{name} answered with an error, so the key wasn't tested. Test again later." ]
      else
        [ "Couldn't reach #{name}. Check this computer is online, then Test again." ]
      end
    when :logos_work then [ "Logos work." ]
    when :rejected
      reason = BRANDFETCH_REASONS.fetch(result.server_said, result.server_said)
      [ "Brandfetch rejected this client ID (#{reason}). Copy it again from the Brandfetch dashboard.", BRANDFETCH_FIX ]
    when :credit_left then [ "Works. #{apify_credit(result)} left this month." ]
    when :wrong_key
      [ "Apify doesn't recognise this key. Copy it again from the Apify console.", [ "Open API keys", ApifyKey::CONSOLE_KEYS_URL ] ]
    when :no_credits then [ "No credit left this month: #{apify_credit(result, spent: true)} spent.", [ "Open Billing", ApifyKey::CONSOLE_BILLING_URL ] ]
    end
  end

  # Where to make a new app password; Proton's Bridge makes its own. Other IMAP server has no page.
  def app_password_fix(provider)
    url = Inbox::PROVIDERS.fetch(provider)[:app_password_url] or return
    label = { "gmail" => "Open App passwords", "proton" => "How Bridge works" }
              .fetch(provider) { "Create an app password for #{Inbox::PROVIDER_NAMES.fetch(provider)}" }
    [ label, url ]
  end

  # An Apify key's credit this month, "$3.75 of $5.00", from what's left or, with spent, what's gone
  # up to the limit.
  def apify_credit(result, spent: false)
    credit = result.credit
    "#{number_to_currency(spent ? credit.limit - credit.left : credit.left)} of #{number_to_currency(credit.limit)}"
  end

  # "[Gmail]/All Mail" as "All Mail", "INBOX" as "Inbox".
  def mailbox_name(mailbox) = mailbox == "INBOX" ? "Inbox" : mailbox.split("/").last
end
