# The Settings page's "Test connection": logs in to an Inbox and opens each mailbox it reads,
# read-only. Success marks the Inbox connected, which also clears a failing one. A refused login
# marks it failing. A network error changes nothing, since the password may well be fine.
class InboxConnectionTest
  Result = Data.define(:ok, :message) do
    def ok? = ok
  end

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
    Result.new(ok: true, message: "Connected to #{@inbox.provider_name} as #{@inbox.address}.")
  rescue Imap::Session::LoginRefused => error
    @inbox.failing!(error.message)
    Result.new(ok: false, message: "#{@inbox.provider_name} refused the login: #{error.message}")
  rescue *Imap::Session::NETWORK_ERRORS => error
    Result.new(ok: false, message: "Couldn't check #{@inbox.provider_name}: #{error.message}")
  end
end
