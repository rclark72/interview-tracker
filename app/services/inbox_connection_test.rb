# The Settings page's "Test connection", also run as soon as an Inbox password is saved: logs in
# to an Inbox and opens each mailbox it reads, read-only. Success marks the Inbox connected, which
# also clears a failing one. A refused login marks it failing and names the likely cause for its
# provider, keeping the server's own words. No network changes nothing, since the password may
# well be fine. Outcomes: docs/onboarding-spec.md section 5; their copy is in KeyTestsHelper.
class InboxConnectionTest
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
    result(:connected, found: @inbox.mailboxes)
  rescue Imap::Session::PasswordUnreadable => error
    @inbox.failing!(error.message)
    result(:password_unreadable)
  rescue Imap::Session::LoginRefused => error
    @inbox.failing!(error.message)
    result(refusal_cause, server_said: error.message)
  rescue *Imap::Session::NETWORK_ERRORS => error
    result(:no_network, server_said: error.message)
  end

  private

  # Only a Workspace account has a Google admin who may block app passwords.
  def refusal_cause
    if @inbox.gmail? then @inbox.google_workspace? ? :refused_ask_admin : :refused_gmail
    elsif @inbox.fastmail? then :refused_basic_plan
    else :refused_app_password
    end
  end

  def result(outcome, **facts) = KeyTestResult.new(outcome:, subject: @inbox.provider, **facts)
end
