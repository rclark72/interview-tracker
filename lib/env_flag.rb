# Reads an on/off environment variable such as SYNC_SCHEDULE.
module EnvFlag
  OFF = %w[0 false off no].freeze

  module_function

  def enabled?(name, default:, env: ENV)
    value = env[name].to_s.strip.downcase
    return default if value.empty?

    !OFF.include?(value)
  end
end
