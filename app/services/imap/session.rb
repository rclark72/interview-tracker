require "net/imap"

module Imap
  # Logs in to an Inbox over TLS, or STARTTLS where the Inbox says so, with its app password, yields the connection, and always
  # logs out. Only Imap::ReadOnlyMailbox may send commands on the connection it yields.
  module Session
    TIMEOUT = 30

    # The server answered the login with NO, or the saved password can't be read. Either way
    # only a new password (or a successful Test connection) fixes it, so the Inbox is failing.
    class LoginRefused < StandardError; end

    # The saved password can't be decrypted, because the encryption keys changed.
    class PasswordUnreadable < LoginRefused; end

    # Everything else that can go wrong talking to a server. These are worth retrying later.
    NETWORK_ERRORS = [
      Net::IMAP::Error, IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError, Timeout::Error
    ].freeze

    module_function

    # client: ->(inbox) { a Net::IMAP-like connection }, for specs.
    def open(inbox, client: method(:connect))
      password = saved_password(inbox)
      imap = client.call(inbox)
      begin
        imap.login(inbox.login_name, password)
      rescue Net::IMAP::NoResponseError => error
        raise LoginRefused, error.message
      end
      yield imap
    ensure
      if imap
        begin
          imap.logout
        rescue Net::IMAP::Error, IOError, SystemCallError
          nil
        end
        imap.disconnect unless imap.disconnected?
      end
    end

    # Never unencrypted: STARTTLS runs before anything else is sent. Only Proton's Bridge on this
    # Mac skips verifying the certificate, which it signs itself.
    def connect(inbox)
      ssl = inbox.self_signed_ok? ? { verify_mode: OpenSSL::SSL::VERIFY_NONE } : {}
      return Net::IMAP.new(inbox.host, port: inbox.port, ssl: ssl.presence || true, open_timeout: TIMEOUT) unless inbox.starttls?

      imap = Net::IMAP.new(inbox.host, port: inbox.port, open_timeout: TIMEOUT)
      begin
        imap.starttls(**ssl)
      rescue StandardError
        imap.disconnect
        raise
      end
      imap
    end

    def saved_password(inbox)
      inbox.app_password.presence || raise(LoginRefused, "No app password is saved")
    rescue ActiveRecord::Encryption::Errors::Decryption
      raise PasswordUnreadable, "The saved app password can't be read, because the encryption keys changed. Enter it again."
    end
  end
end
