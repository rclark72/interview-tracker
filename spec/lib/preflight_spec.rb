require "rails_helper"
require "tmpdir"

RSpec.describe Preflight do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      File.write(File.join(dir, ".tool-versions"), "ruby 3.3.14\nnodejs 22.1.0\n")
      example.run
    end
  end

  # A ready Ubuntu 24.04 machine with mise active: every command a canned output.
  let(:outputs) do
    {
      "uname -s" => "Linux\n",
      "cat /etc/os-release" => %(NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\nVERSION_ID="24.04"\n),
      "command -v mise" => "/home/owner/.local/bin/mise\n",
      %(/home/owner/.local/share/mise/installs/ruby/3.3.14/bin/ruby -e 'require "psych"; require "openssl"; require "zlib"') => "",
      "command -v redis-server" => "/usr/bin/redis-server\n",
      "command -v redis-cli" => "/usr/bin/redis-cli\n",
      "redis-server --version" => "Redis server v=7.0.15 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=d064f9f48c901a92\n",
      "apt-cache policy redis-server" => "redis-server:\n  Installed: 5:7.0.15-1build2\n  Candidate: 5:7.0.15-1build2\n",
      "command -v cc" => "/usr/bin/cc\n",
      "command -v make" => "/usr/bin/make\n",
      "xcode-select -p" => "/Library/Developer/CommandLineTools\n"
    }
  end
  let(:env) { { "HOME" => @root, "MISE_SHELL" => "bash" } }
  let(:ruby_version) { "3.3.14" }
  # The interpreter running bin/setup, whose RUBY_VERSION is checked: the
  # libraries are checked in the same one, not whichever ruby PATH finds.
  let(:ruby) { "/home/owner/.local/share/mise/installs/ruby/3.3.14/bin/ruby" }
  let(:busy_ports) { [] }

  def preflight(**options)
    run = ->(command) { outputs[command] }
    described_class.new(root: @root, run: run, env: env, ruby_version: ruby_version, ruby: ruby,
                        port_free: ->(port) { !busy_ports.include?(port) }, **options)
  end

  def fixes = preflight.problems.map(&:fix)

  it "finds nothing wrong on a ready machine" do
    expect(preflight.problems).to be_empty
  end

  describe "Ruby" do
    let(:ruby_version) { "3.3.6" }

    it "wants the exact version in .tool-versions and names mise's command" do
      problem = preflight.problems.sole
      expect(problem.title).to eq("Ruby 3.3.14 is needed; this is Ruby 3.3.6.")
      expect(problem.fix).to eq("mise install")
      expect(problem.note).to be_nil
    end

    {
      "mise without its shell hook" => [
        { "command -v mise" => "/home/owner/.local/bin/mise\n" }, {},
        "mise install", "Then open a new shell."
      ],
      "asdf" => [
        { "command -v mise" => nil, "command -v asdf" => "/usr/local/bin/asdf\n", "asdf plugin list" => "nodejs\nruby\n" },
        { "PATH" => "/home/owner/.asdf/shims:/usr/bin" },
        "asdf install ruby 3.3.14", nil
      ],
      "asdf without its Ruby plugin" => [
        { "command -v mise" => nil, "command -v asdf" => "/usr/local/bin/asdf\n", "asdf plugin list" => "nodejs\n" },
        { "PATH" => "/home/owner/.asdf/shims:/usr/bin" },
        "asdf plugin add ruby && asdf install ruby 3.3.14", nil
      ],
      "rbenv, which doesn't read .tool-versions" => [
        { "command -v mise" => nil, "command -v rbenv" => "/usr/bin/rbenv\n" }, { "RBENV_SHELL" => "zsh" },
        "rbenv install 3.3.14 && rbenv local 3.3.14", nil
      ],
      "rbenv without its shell hook" => [
        { "command -v mise" => nil, "command -v rbenv" => "/usr/bin/rbenv\n" }, {},
        "rbenv install 3.3.14 && rbenv local 3.3.14", "Then open a new shell."
      ],
      "chruby, which doesn't read .tool-versions" => [
        { "command -v mise" => nil }, { "RUBY_ROOT" => "/opt/rubies/ruby-3.3.6" },
        "ruby-install ruby 3.3.14 && echo 3.3.14 > .ruby-version", "Then open a new shell."
      ],
      "no version manager" => [
        { "command -v mise" => nil }, { "SHELL" => "/bin/zsh" },
        %(curl https://mise.run | sh && echo 'eval "$(~/.local/bin/mise activate zsh)"' >> ~/.zshrc),
        "No Ruby version manager found, so this installs mise. Then open a new shell and run `mise install`."
      ],
      "no version manager on macOS" => [
        { "command -v mise" => nil, "uname -s" => "Darwin\n" }, { "SHELL" => "/bin/zsh" },
        %(brew install mise && echo 'eval "$(mise activate zsh)"' >> ~/.zshrc),
        "No Ruby version manager found, so this installs mise. Then open a new shell and run `mise install`."
      ]
    }.each do |machine, (commands, variables, fix, note)|
      it "names the command for #{machine}" do
        outputs.merge!(commands)
        env.delete("MISE_SHELL")
        env.merge!(variables)

        expect(preflight.problems.sole).to have_attributes(fix: fix, note: note)
      end
    end

    context "when it is the right version" do
      let(:ruby_version) { "3.3.14" }

      it "needs psych, openssl and zlib to load, and names this distribution's build packages" do
        outputs[%(/home/owner/.local/share/mise/installs/ruby/3.3.14/bin/ruby -e 'require "psych"; require "openssl"; require "zlib"')] = nil

        expect(preflight.problems.sole).to have_attributes(
          title: "Ruby 3.3.14 was built without psych, openssl or zlib.",
          fix: "sudo apt install build-essential autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev",
          note: "Then reinstall Ruby 3.3.14 with your version manager."
        )
      end
    end
  end

  describe "Redis" do
    let(:jammy) { %(NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\nVERSION_ID="22.04"\n) }
    let(:fedora) { %(NAME="Fedora Linux"\nID=fedora\nVERSION_ID=42\n) }

    let(:jammy_apt) { "redis-server:\n  Installed: (none)\n  Candidate: 5:6.0.16-1ubuntu1\n" }

    it "needs 7.0 or later, from Redis's own APT repository on Ubuntu 22.04" do
      outputs["cat /etc/os-release"] = jammy
      outputs["apt-cache policy redis-server"] = jammy_apt
      outputs["redis-server --version"] = "Redis server v=6.0.16 sha=00000000:0 malloc=jemalloc-5.2.1 bits=64 build=a3fdef44459b3ad6\n"

      problem = preflight.problems.sole
      expect(problem.title).to eq("Redis 7.0 or later is needed (Sidekiq 8 requires it); this is Redis 6.0.16.")
      expect(problem.fix).to start_with("sudo apt-get install lsb-release curl gpg && ")
        .and include("https://packages.redis.io/deb $(lsb_release -cs) main")
        .and end_with("sudo apt-get install redis && sudo systemctl disable --now redis-server")
    end

    it "asks APT which Redis it would install, so Debian derivatives such as Linux Mint 21 get the right command" do
      outputs["cat /etc/os-release"] = %(NAME="Linux Mint"\nID=linuxmint\nID_LIKE="ubuntu debian"\nVERSION_ID="21.3"\n)
      outputs.merge!("command -v redis-server" => nil, "apt-cache policy redis-server" => jammy_apt)

      expect(preflight.problems.sole.fix).to start_with("sudo apt-get install lsb-release curl gpg && ")
    end

    {
      "Ubuntu 24.04" => [ {}, "sudo apt install redis-server && sudo systemctl disable --now redis-server" ],
      "macOS" => [ { "uname -s" => "Darwin\n" }, "brew install redis" ],
      "Fedora" => [ { "cat /etc/os-release" => %(ID=fedora\nVERSION_ID=42\n) },
                    "sudo dnf install valkey valkey-compat-redis" ]
    }.each do |machine, (commands, fix)|
      it "names the install command for #{machine} when it is missing" do
        outputs.merge!(commands).merge!("command -v redis-server" => nil, "redis-server --version" => nil)

        expect(preflight.problems.sole).to have_attributes(title: "Redis is not installed (redis-server is not on PATH).",
                                                           fix: fix)
      end
    end

    it "needs redis-cli too" do
      outputs["command -v redis-cli"] = nil

      expect(preflight.problems.sole).to have_attributes(title: "redis-cli is not on PATH.",
                                                         fix: "sudo apt install redis-server && sudo systemctl disable --now redis-server")
    end

    it "accepts Fedora's Valkey under Redis's names" do
      outputs["cat /etc/os-release"] = fedora
      outputs["redis-server --version"] = "Valkey server v=8.0.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=bcd1a9ae5de4c946\n"

      expect(preflight.problems).to be_empty
    end

    context "with something already on REDIS_PORT" do
      let(:busy_ports) { [ 6379 ] }

      it "names the system Redis service to stop, or another port that bin/dev and the app keep using" do
        expect(preflight.problems.sole).to have_attributes(
          title: "Something is already answering on port 6379, Redis's port (REDIS_PORT).",
          fix: "sudo systemctl disable --now redis-server",
          note: "Or use another port from now on: echo 'export REDIS_PORT=6380' >> ~/.bashrc, then open a new shell."
        )
        env["SHELL"] = "/bin/zsh"
        expect(preflight.problems.sole.note).to include(">> ~/.zshrc")
      end

      it "stops Valkey on Fedora and Homebrew's service on macOS" do
        outputs["cat /etc/os-release"] = fedora
        expect(preflight.problems.sole.fix).to eq("sudo systemctl disable --now valkey")

        outputs["uname -s"] = "Darwin\n"
        expect(preflight.problems.sole.fix).to eq("brew services stop redis")
      end

      it "checks REDIS_PORT when it is set" do
        env["REDIS_PORT"] = "6390"

        expect(preflight.problems).to be_empty
      end
    end
  end

  describe "C compiler and make" do
    it "names this distribution's build tools" do
      outputs["command -v make"] = nil
      expect(preflight.problems.sole).to have_attributes(title: "A C compiler and make are needed to build gems.",
                                                         fix: "sudo apt install build-essential")

      outputs["cat /etc/os-release"] = %(ID=fedora\nVERSION_ID=42\n)
      expect(preflight.problems.sole.fix).to eq("sudo dnf install gcc make")
    end

    it "asks xcode-select on macOS, where cc is a stub until the Command Line Tools are installed" do
      outputs.merge!("uname -s" => "Darwin\n", "xcode-select -p" => nil)

      expect(preflight.problems.sole).to have_attributes(fix: "xcode-select --install")
    end
  end

  describe "web port" do
    let(:busy_ports) { [ 3000 ] }

    it "needs PORT, 3000 by default, free, and names the command that shows what is on it" do
      expect(preflight.problems.sole).to have_attributes(
        title: "Something is already answering on port 3000, the web port (PORT).",
        fix: "ss -ltnp 'sport = :3000'",
        note: "That shows what is listening; stop it, or use another port from now on: " \
              "echo 'export PORT=3001' >> ~/.bashrc, then open a new shell."
      )
      env["PORT"] = "3005"
      expect(preflight.problems).to be_empty
    end

    it "uses lsof on macOS" do
      outputs["uname -s"] = "Darwin\n"

      expect(preflight.problems.sole.fix).to eq("lsof -nP -iTCP:3000 -sTCP:LISTEN")
    end

    it "isn't checked when the server won't start, though Redis's port still is" do
      busy_ports << 6379

      expect(preflight(check_web_port: false).problems.sole.title)
        .to eq("Something is already answering on port 6379, Redis's port (REDIS_PORT).")
    end
  end

  describe ".answering?" do
    it "is true while something listens on the port, false once it stops" do
      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      expect(described_class.answering?(port)).to be(true)

      server.close
      expect(described_class.answering?(port)).to be(false)
    end
  end

  describe "#report" do
    let(:ruby_version) { "3.3.6" }
    let(:busy_ports) { [ 6379 ] }

    it "lists every problem at once with its fix" do
      outputs["cat /etc/os-release"] = %(NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\nVERSION_ID="22.04"\n)
      outputs["apt-cache policy redis-server"] = "redis-server:\n  Installed: 5:6.0.16-1ubuntu1\n  Candidate: 5:6.0.16-1ubuntu1\n"
      outputs["redis-server --version"] = "Redis server v=6.0.16 sha=00000000:0\n"

      report = preflight.report
      expect(report).to start_with(<<~TEXT.chomp)
        bin/setup stopped before installing anything. Fix these, then run bin/setup again:

        1. Ruby 3.3.14 is needed; this is Ruby 3.3.6.
             mise install

        2. Redis 7.0 or later is needed (Sidekiq 8 requires it); this is Redis 6.0.16.
             sudo apt-get install lsb-release curl gpg && curl
      TEXT
      expect(report).to end_with(<<~TEXT)
        3. Something is already answering on port 6379, Redis's port (REDIS_PORT).
             sudo systemctl disable --now redis-server
           Or use another port from now on: echo 'export REDIS_PORT=6380' >> ~/.bashrc, then open a new shell.
      TEXT
    end

    context "on a ready machine" do
      let(:ruby_version) { "3.3.14" }
      let(:busy_ports) { [] }

      it "is nil" do
        expect(preflight.report).to be_nil
      end
    end
  end
end
