require "net/imap"

module Imap
  # Logs in to an Inbox over TLS with its app password, yields the connection, and always
  # logs out. Only Imap::ReadOnlyMailbox may send commands on the connection it yields.
  module Session
    TIMEOUT = 30

    # The server answered the login with NO, or the saved password can't be read. Either way
    # only a new password (or a successful Test connection) fixes it, so the Inbox is failing.
    class LoginRefused < StandardError; end

    # Everything else that can go wrong talking to a server. These are worth retrying later.
    NETWORK_ERRORS = [
      Net::IMAP::Error, IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError, Timeout::Error
    ].freeze

    module_function

    # client: ->(host, port) { a Net::IMAP-like connection }, for specs.
    def open(inbox, client: method(:connect))
      password = saved_password(inbox)
      imap = client.call(inbox.host, inbox.port)
      begin
        imap.login(inbox.address, password)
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

    def connect(host, port)
      Net::IMAP.new(host, port:, ssl: true, open_timeout: TIMEOUT)
    end

    def saved_password(inbox)
      inbox.app_password.presence || raise(LoginRefused, "No app password is saved")
    rescue ActiveRecord::Encryption::Errors::Decryption
      raise LoginRefused, "The saved app password can't be read, because the encryption keys changed. Enter it again."
    end
  end
end
