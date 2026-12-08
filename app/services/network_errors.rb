# What can go wrong reaching a server over the network: DNS, refused or dropped connections, TLS
# and timeouts. Worth retrying later, since the key or password may well be fine.
NetworkErrors = [ IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError, Timeout::Error ].freeze
