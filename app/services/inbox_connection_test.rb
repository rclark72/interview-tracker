# The Settings page's "Test connection", also run as soon as an Inbox password is saved: logs in
# to an Inbox and opens each mailbox it reads, read-only. Success marks the Inbox connected, which
# also clears a failing one. A refused login marks it failing and names the likely cause for its
# provider, keeping the server's own words. No network changes nothing, since the password may
# well be fine. Copy: docs/onboarding-spec.md section 5 and issue #113.
class InboxConnectionTest
  Result = KeyTestResult

  # The likely cause of a refusal, per provider; any other provider gets REFUSED_APP_PASSWORD.
  REFUSED = {
    "gmail" => {
      outcome: :refused_ask_admin,
      message: "Gmail refused the login. Most likely the app password was mistyped or has been cancelled. " \
               "If this is a work or school account, your Google admin may block app passwords: ask them, or use another Inbox.",
      fix_label: "Open App passwords", fix_url: "https://myaccount.google.com/apppasswords"
    },
    "fastmail" => {
      outcome: :refused_basic_plan,
      message: "Fastmail refused the login. Check you pasted the app password, not your Fastmail password. " \
               "Basic plans can't do this: upgrade, or use another Inbox."
    }
  }.freeze
  REFUSED_APP_PASSWORD = "%s refused the login. Check you pasted an app password, not your usual password.".freeze

  def self.call(inbox, **options)
    new(inbox, **options).call
  end

  # connect: ->(inbox, &block) { yields a logged-in Net::IMAP-like connection }
  def initialize(inbox, connect: Imap::Session.method(:open))
    @inbox = inbox
    @connect = connect
  end

  def call
    @connect.call(@inbox) do |imap|
      @inbox.mailboxes.each { |mailbox| Imap::ReadOnlyMailbox.new(imap).open(mailbox) }
    end
    @inbox.connected!
    result(outcome: :connected, ok: true, message: "Connected to #{@inbox.provider_name} as #{@inbox.address}.")
  rescue Imap::Session::PasswordUnreadable => error
    @inbox.failing!(error.message)
    result(outcome: :password_unreadable, ok: false, message: error.message, saved_anyway: false)
  rescue Imap::Session::LoginRefused => error
    @inbox.failing!(error.message)
    refused(error.message)
  rescue *Imap::Session::NETWORK_ERRORS => error
    result(outcome: :no_network, ok: false, server_said: error.message,
           message: "Couldn't reach #{server_name}. Check this computer is online, then Test again.")
  end

  private

  def refused(server_said)
    cause = REFUSED.fetch(@inbox.provider) do
      { outcome: :refused_app_password, message: format(REFUSED_APP_PASSWORD, server_name) }
    end
    fix = { fix_label: app_password_label, fix_url: @inbox.app_password_url }
    result(ok: false, server_said:, **fix.merge(cause))
  end

  def result(**attributes)
    KeyTestResult.new(for_form: "inbox-#{@inbox.id}", **attributes)
  end

  # Other IMAP server is known by its host.
  def server_name = @inbox.other? ? @inbox.host : @inbox.provider_name

  def app_password_label
    @inbox.proton? ? "How Bridge works" : "Create an app password for #{@inbox.provider_name}"
  end
end
