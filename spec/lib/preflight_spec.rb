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
      %(ruby -e 'require "psych"; require "openssl"; require "zlib"') => "",
      "command -v redis-server" => "/usr/bin/redis-server\n",
      "command -v redis-cli" => "/usr/bin/redis-cli\n",
      "redis-server --version" => "Redis server v=7.0.15 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=d064f9f48c901a92\n",
      "command -v cc" => "/usr/bin/cc\n",
      "command -v make" => "/usr/bin/make\n"
    }
  end
  let(:env) { { "HOME" => @root, "MISE_SHELL" => "bash" } }
  let(:ruby_version) { "3.3.14" }
  let(:busy_ports) { [] }

  def preflight(**options)
    run = ->(command) { outputs[command] }
    described_class.new(root: @root, run: run, env: env, ruby_version: ruby_version,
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
        outputs[%(ruby -e 'require "psych"; require "openssl"; require "zlib"')] = nil

        expect(preflight.problems.sole).to have_attributes(
          title: "Ruby 3.3.14 was built without psych, openssl or zlib.",
          fix: "sudo apt install build-essential autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev",
          note: "Then reinstall Ruby 3.3.14 with your version manager."
        )
      end
    end
  end
end
