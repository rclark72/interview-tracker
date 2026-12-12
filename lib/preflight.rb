require "open3"
require "rbconfig"
require "shellwords"
require "socket"

# What bin/setup checks before it installs anything: the exact Ruby, Redis,
# a C compiler and free ports. Every problem comes back at once, each with the
# command that fixes it on this machine.
#
# Plain Ruby that an older system Ruby can still run, so a newcomer with the
# wrong Ruby gets the hint instead of a syntax error.
class Preflight
  Problem = Struct.new(:title, :fix, :note)

  NEW_SHELL = "Then open a new shell.".freeze

  # Each platform's commands, by what they do. ruby_build_packages are what
  # Ruby needs at build time to have psych, openssl and zlib.
  COMMANDS = {
    mac: {
      ruby_build_packages: "brew install openssl@3 readline libyaml gmp autoconf",
      build_tools: "xcode-select --install",
      install_redis: "brew install redis",
      stop_redis: "brew services stop redis"
    },
    debian: {
      ruby_build_packages: "sudo apt install build-essential autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev",
      build_tools: "sudo apt install build-essential",
      install_redis: "sudo apt install redis-server && sudo systemctl disable --now redis-server",
      stop_redis: "sudo systemctl disable --now redis-server"
    },
    fedora: {
      ruby_build_packages: "sudo dnf install autoconf gcc patch make bzip2 openssl-devel libyaml-devel libffi-devel " \
                           "readline-devel gdbm-devel ncurses-devel perl-FindBin",
      build_tools: "sudo dnf install gcc make",
      install_redis: "sudo dnf install valkey valkey-compat-redis",
      stop_redis: "sudo systemctl disable --now valkey"
    },
    other: {
      ruby_build_packages: "Install the build environment in https://github.com/rbenv/ruby-build/wiki#suggested-build-environment",
      build_tools: "Install a C compiler (cc) and make with your package manager.",
      install_redis: "Install Redis 7.0 or later: https://redis.io/docs/latest/operate/oss_and_stack/install/",
      stop_redis: "sudo systemctl disable --now redis-server"
    }
  }.freeze

  # For Debian and Ubuntu releases whose own Redis is older than 7.0.
  REDIS_APT_REPOSITORY =
    "sudo apt-get install lsb-release curl gpg && " \
    "curl -fsSL https://packages.redis.io/gpg | sudo gpg --dearmor -o /usr/share/keyrings/redis-archive-keyring.gpg && " \
    'echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" ' \
    "| sudo tee /etc/apt/sources.list.d/redis.list && sudo apt-get update && " \
    "sudo apt-get install redis && sudo systemctl disable --now redis-server".freeze

  # Both loopback addresses: a server bound to localhost may listen on either.
  def self.answering?(port)
    %w[127.0.0.1 ::1].any? do |host|
      Socket.tcp(host, port, connect_timeout: 1).close
      true
    rescue SystemCallError, SocketError
      false
    end
  end

  # check_web_port is false when bin/setup won't start the server. Redis's
  # port is checked either way (bin/dev starts its own Redis there) except in a
  # linked worktree, where bin/branch picks free ports for both
  # (check_redis_port: false).
  # ruby and ruby_version are the interpreter running bin/setup, which
  # bin/setup found on PATH, as bin/rails and bundle will.
  def initialize(root:, run: nil, env: ENV, ruby_version: RUBY_VERSION, ruby: RbConfig.ruby, port_free: nil,
                 check_web_port: true, check_redis_port: true)
    @root = root
    @ruby = ruby
    @run = run || method(:shell)
    @env = env
    @ruby_version = ruby_version
    @port_free = port_free || method(:nothing_answering?)
    @check_web_port = check_web_port
    @check_redis_port = check_redis_port
  end

  def problems
    @problems ||= ruby_problems + redis_problems + build_tool_problems + web_port_problems
  end

  # Every problem with its fix, numbered, or nil when there is none.
  def report
    return if problems.empty?

    items = problems.each_with_index.map do |problem, index|
      lines = [ "#{index + 1}. #{problem.title}" ]
      lines << "     #{problem.fix}" if problem.fix
      lines << "   #{problem.note}" if problem.note
      lines.join("\n") + "\n"
    end
    "bin/setup stopped before installing anything. Fix these, then run bin/setup again:\n\n#{items.join("\n")}"
  end

  def wanted_ruby
    @wanted_ruby ||= File.read(File.join(@root, ".tool-versions"))[/^ruby\s+(\S+)/, 1] or
      raise ArgumentError, ".tool-versions has no ruby line"
  end

  private

  def ruby_problems
    if @ruby_version != wanted_ruby
      fix, note = ruby_fix
      [ Problem.new("Ruby #{wanted_ruby} is needed; this is Ruby #{@ruby_version}.", fix, note) ]
    elsif @run.call(%(#{Shellwords.escape(@ruby)} -e 'require "psych"; require "openssl"; require "zlib"')).nil?
      [ Problem.new("Ruby #{wanted_ruby} was built without psych, openssl or zlib.", platform_command(:ruby_build_packages),
                    "Then reinstall Ruby #{wanted_ruby} with your version manager.") ]
    else
      []
    end
  end

  # Debian and Ubuntu start a system Redis the Procfile's own would clash with.
  # Fedora 41 and later ship Valkey, with Redis's command names in a compat package.
  def redis_problems
    found = []
    if !command?("redis-server")
      found << Problem.new("Redis is not installed (redis-server is not on PATH).", redis_install)
    else
      version = @run.call("redis-server --version").to_s[/v=(\d+(?:\.\d+)*)/, 1]
      if version.nil? || Gem::Version.new(version) < Gem::Version.new("7.0")
        found << Problem.new("Redis 7.0 or later is needed (Sidekiq 8 requires it); this is Redis #{version || 'of an unknown version'}.",
                                redis_install)
      end
      found << Problem.new("redis-cli is not on PATH.", redis_install) unless command?("redis-cli")
    end
    port = Integer(@env.fetch("REDIS_PORT", "6379"))
    if @check_redis_port && !@port_free.call(port)
      found << Problem.new("Something is already answering on port #{port}, Redis's port (REDIS_PORT).",
                              platform_command(:stop_redis), "Or #{another_port('REDIS_PORT', port)}")
    end
    found
  end

  def redis_install
    platform == :debian && apt_redis_too_old? ? REDIS_APT_REPOSITORY : platform_command(:install_redis)
  end

  # Ubuntu before 24.04 and Debian before 12 package a Redis older than 7.0,
  # and so may their derivatives, whose own version numbers say nothing about
  # it. APT knows which Redis it would install.
  def apt_redis_too_old?
    candidate = @run.call("apt-cache policy redis-server").to_s[/Candidate: (?:\d+:)?(\d+(?:\.\d+)*)/, 1]
    candidate.nil? || Gem::Version.new(candidate) < Gem::Version.new("7.0")
  end

  # Twelve locked gems compile C extensions at bundle install. On macOS, cc is a
  # stub that opens an installer dialog until the Command Line Tools are there.
  def build_tool_problems
    ready = mac? ? !@run.call("xcode-select -p").nil? : command?("cc") && command?("make")
    ready ? [] : [ Problem.new("A C compiler and make are needed to build gems.", platform_command(:build_tools)) ]
  end

  def web_port_problems
    port = Integer(@env.fetch("PORT", "3000"))
    return [] if !@check_web_port || @port_free.call(port)

    listening = mac? ? "lsof -nP -iTCP:#{port} -sTCP:LISTEN" : "ss -ltnp 'sport = :#{port}'"
    [ Problem.new("Something is already answering on port #{port}, the web port (PORT).", listening,
                  "That shows what is listening; stop it, or #{another_port('PORT', port)}") ]
  end

  # bin/setup, bin/dev, the Procfile and Sidekiq all read the variable from the
  # environment, so it goes in the shell's startup file to last.
  def another_port(variable, port)
    "use another port from now on: echo 'export #{variable}=#{port + 1}' >> ~/.#{shell_name}rc, then open a new shell."
  end

  def shell_name
    File.basename(@env["SHELL"].to_s) == "zsh" ? "zsh" : "bash"
  end

  # The install command for the version manager found, and whether a new shell
  # is needed before it switches Ruby. rbenv and chruby don't read
  # .tool-versions, so their command selects the version too. bin/setup's sh
  # preflight repeats this for when there is no Ruby to run it; keep them alike
  # (spec/bin/setup_spec.rb checks).
  def ruby_fix
    version = wanted_ruby
    case version_manager
    when :mise
      [ "mise install", (NEW_SHELL unless @env["MISE_SHELL"]) ]
    when :asdf
      plugin = @run.call("asdf plugin list").to_s.match?(/^ruby$/) ? "" : "asdf plugin add ruby && "
      [ "#{plugin}asdf install ruby #{version}", (NEW_SHELL unless @env["PATH"].to_s.include?("asdf/shims")) ]
    when :rbenv
      [ "rbenv install #{version} && rbenv local #{version}", (NEW_SHELL unless @env["RBENV_SHELL"]) ]
    when :chruby
      [ "ruby-install ruby #{version} && echo #{version} > .ruby-version", NEW_SHELL ]
    else
      install = mac? ? "brew install mise" : "curl https://mise.run | sh"
      mise = mac? ? "mise" : "~/.local/bin/mise"
      [ %(#{install} && echo 'eval "$(#{mise} activate #{shell_name})"' >> ~/.#{shell_name}rc),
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

  def platform_command(name)
    COMMANDS.fetch(platform).fetch(name)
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

  def nothing_answering?(port)
    !self.class.answering?(port)
  end
end
