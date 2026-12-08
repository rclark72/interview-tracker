# Where a port is reachable from the browser when the app runs in a GitHub
# Codespace, which forwards each port to its own https address. Plain Ruby, so
# bin/setup can use it before the bundle is installed.
module Codespace
  module_function

  # The forwarding domain, such as "app.github.dev", or nil outside a codespace.
  def domain(env: ENV)
    return unless env["CODESPACES"] == "true"

    env["GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN"].to_s.then { |value| value unless value.empty? }
  end

  # The port's forwarded address, or nil outside a codespace.
  def url(port, env: ENV)
    name = env["CODESPACE_NAME"].to_s
    host_domain = domain(env:)
    "https://#{name}-#{port}.#{host_domain}" if host_domain && !name.empty?
  end
end
