require "net/imap"

module Imap
  # Logs in to an Inbox over TLS with its app password, yields the connection, and always
  # logs out. Only Imap::ReadOnlyMailbox may send commands on the connection it yields.
  module Session
    TIMEOUT = 30

    module_function

    def open(inbox)
      imap = Net::IMAP.new(inbox.host, port: inbox.port, ssl: true, open_timeout: TIMEOUT)
      imap.login(inbox.address, inbox.app_password)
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
  end
end
