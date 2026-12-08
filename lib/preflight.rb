require "open3"

# What bin/setup checks before it installs anything: the exact Ruby, Redis,
# a C compiler and free ports. Every problem comes back at once, each with the
# command that fixes it on this machine.
#
# Plain Ruby that an older system Ruby can still run, so a newcomer with the
# wrong Ruby gets the hint instead of a syntax error.
class Preflight
  Problem = Struct.new(:title, :fix, :note)

  def initialize(root:, run: nil, env: ENV, ruby_version: RUBY_VERSION, port_free: nil)
    @root = root
    @run = run || method(:shell)
    @env = env
    @ruby_version = ruby_version
    @port_free = port_free || method(:bindable?)
  end

  LIBRARIES = %(ruby -e 'require "psych"; require "openssl"; require "zlib"').freeze

  # The packages Ruby needs at build time to have psych, openssl and zlib.
  RUBY_BUILD_PACKAGES = {
    mac: "brew install openssl@3 readline libyaml gmp autoconf",
    debian: "sudo apt install build-essential autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev",
    fedora: "sudo dnf install autoconf gcc patch make bzip2 openssl-devel libyaml-devel libffi-devel " \
            "readline-devel gdbm-devel ncurses-devel perl-FindBin",
    other: "Install the build environment in https://github.com/rbenv/ruby-build/wiki#suggested-build-environment"
  }.freeze

  REDIS_APT_REPOSITORY =
    "sudo apt-get install lsb-release curl gpg && " \
    "curl -fsSL https://packages.redis.io/gpg | sudo gpg --dearmor -o /usr/share/keyrings/redis-archive-keyring.gpg && " \
    'echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" ' \
    "| sudo tee /etc/apt/sources.list.d/redis.list && sudo apt-get update && " \
    "sudo apt-get install redis && sudo systemctl disable --now redis-server".freeze

  def problems
    ruby_problems + redis_problems
  end

  def wanted_ruby
    line = File.read(File.join(@root, ".tool-versions"))[/^ruby\s+(\S+)/, 1]
    line or raise ArgumentError, ".tool-versions has no ruby line"
  end

  private

  def ruby_problems
    if @ruby_version != wanted_ruby
      fix, note = ruby_fix
      [ Problem.new("Ruby #{wanted_ruby} is needed; this is Ruby #{@ruby_version}.", fix, note) ]
    elsif @run.call(LIBRARIES).nil?
      [ Problem.new("Ruby #{wanted_ruby} was built without psych, openssl or zlib.", RUBY_BUILD_PACKAGES[platform],
                    "Then reinstall Ruby #{wanted_ruby} with your version manager.") ]
    else
      []
    end
  end

  # Debian and Ubuntu start a system Redis the Procfile's own would clash with.
  # Fedora 41 and later ship Valkey, with Redis's command names in a compat package.
  def redis_problems
    problems = []
    if !command?("redis-server")
      problems << Problem.new("Redis is not installed (redis-server is not on PATH).", redis_install)
    else
      version = @run.call("redis-server --version").to_s[/v=(\d+(?:\.\d+)*)/, 1]
      if version.nil? || Gem::Version.new(version) < Gem::Version.new("7.0")
        problems << Problem.new("Redis 7.0 or later is needed (Sidekiq 8 requires it); this is Redis #{version || 'of an unknown version'}.",
                                redis_install)
      end
      problems << Problem.new("redis-cli is not on PATH.", redis_install) unless command?("redis-cli")
    end
    port = Integer(@env.fetch("REDIS_PORT", "6379"))
    unless @port_free.call(port)
      problems << Problem.new("Something is already answering on port #{port}, Redis's port (REDIS_PORT).",
                              stop_redis, "Or use another port: REDIS_PORT=#{port + 1} bin/setup")
    end
    problems
  end

  def redis_install
    case platform
    when :mac then "brew install redis"
    when :fedora then "sudo dnf install valkey valkey-compat-redis"
    when :debian
      old_debian? ? REDIS_APT_REPOSITORY : "sudo apt install redis-server && sudo systemctl disable --now redis-server"
    else "Install Redis 7.0 or later: https://redis.io/docs/latest/operate/oss_and_stack/install/"
    end
  end

  # Ubuntu before 24.04 and Debian before 12 package a Redis older than 7.0.
  def old_debian?
    return false unless os_release["VERSION_ID"] # Debian testing and sid

    version = os_release["VERSION_ID"].to_f
    os_release["ID"] == "ubuntu" ? version < 24 : os_release["ID"] == "debian" && version < 12
  end

  def stop_redis
    case platform
    when :mac then "brew services stop redis"
    when :fedora then "sudo systemctl disable --now valkey"
    else "sudo systemctl disable --now redis-server"
    end
  end

  NEW_SHELL = "Then open a new shell.".freeze

  # The install command for the version manager found, and whether a new shell
  # is needed before it switches Ruby. rbenv and chruby don't read
  # .tool-versions, so their command selects the version too.
  def ruby_fix
    version = wanted_ruby
    case version_manager
    when :mise
      [ "mise install", (NEW_SHELL unless @env["MISE_SHELL"]) ]
    when :asdf
      plugin = installed?("asdf plugin list", /^ruby$/) ? "" : "asdf plugin add ruby && "
      [ "#{plugin}asdf install ruby #{version}", (NEW_SHELL unless @env["PATH"].to_s.include?("asdf/shims")) ]
    when :rbenv
      [ "rbenv install #{version} && rbenv local #{version}", (NEW_SHELL unless @env["RBENV_SHELL"]) ]
    when :chruby
      [ "ruby-install ruby #{version} && echo #{version} > .ruby-version", NEW_SHELL ]
    else
      shell = File.basename(@env["SHELL"].to_s) == "zsh" ? "zsh" : "bash"
      install = mac? ? "brew install mise" : "curl https://mise.run | sh"
      mise = mac? ? "mise" : "~/.local/bin/mise"
      [ %(#{install} && echo 'eval "$(#{mise} activate #{shell})"' >> ~/.#{shell}rc),
        "No Ruby version manager found, so this installs mise. Then open a new shell and run `mise install`." ]
    end
  end

  def version_manager
    %i[mise asdf rbenv].find { |name| command?(name) } ||
      (:chruby if @env["RUBY_ROOT"] || @run.call("test -d /opt/rubies || test -d ~/.rubies"))
  end

  def command?(name)
    !@run.call("command -v #{name}").nil?
  end

  def installed?(command, pattern)
    @run.call(command).to_s.match?(pattern)
  end

  def mac?
    platform == :mac
  end

  # :mac, :debian (Ubuntu too), :fedora or :other.
  def platform
    @platform ||=
      if @run.call("uname -s").to_s.strip == "Darwin"
        :mac
      else
        ids = [ os_release["ID"], *os_release["ID_LIKE"].to_s.split ]
        if (ids & %w[debian ubuntu]).any? then :debian
        elsif ids.include?("fedora") then :fedora
        else :other
        end
      end
  end

  def os_release
    @os_release ||= @run.call("cat /etc/os-release").to_s.each_line.each_with_object({}) do |line, fields|
      key, value = line.strip.split("=", 2)
      fields[key] = value.delete('"') if value
    end
  end

  def shell(command)
    out, status = Open3.capture2e("sh", "-c", command, chdir: @root)
    out if status.success?
  end

  def bindable?(port)
    require "socket"
    TCPServer.new("127.0.0.1", port).close
    true
  rescue Errno::EADDRINUSE, Errno::EACCES
    false
  end
end
