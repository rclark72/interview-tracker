require "rails_helper"
require "open3"
require "tmpdir"

# bin/setup's sh preflight, run with a PATH of stub executables only, so no
# real Ruby or version manager on this machine is seen.
RSpec.describe "bin/setup" do
  around do |example|
    Dir.mktmpdir do |dir|
      @bin = dir
      example.run
    end
  end

  def stub(name, script = "exit 0")
    path = File.join(@bin, name)
    File.write(path, "#!/bin/sh\n#{script}\n")
    File.chmod(0o755, path)
  end

  def machine(variables = {})
    { "PATH" => @bin, "HOME" => @bin, "SHELL" => "/bin/bash" }.merge(variables)
  end

  def setup(*args, env: machine)
    Open3.capture2e(env, "/bin/sh", Rails.root.join("bin/setup").to_s, *args, unsetenv_others: true)
  end

  # What Preflight says about a wrong Ruby on the same stubbed machine.
  def preflight_hint(env)
    run = lambda do |command|
      out, status = Open3.capture2e(env, "/bin/sh", "-c", command, unsetenv_others: true)
      out if status.success?
    end
    Preflight.new(root: Rails.root.to_s, run: run, env: env, ruby_version: "0").problems.first
  end

  let(:ruby) { File.read(Rails.root.join(".tool-versions"))[/^ruby (\S+)/, 1] }

  it "stops with the install command when there is no Ruby, then hands over to Ruby once there is" do
    stub("uname", "echo Linux")
    stub("rbenv")

    output, status = setup("--skip-server")
    expect(status.exitstatus).to eq(1)
    expect(output).to include("bin/setup needs Ruby #{ruby}, and there is no working ruby on PATH.")
    expect(output).to include("rbenv install #{ruby} && rbenv local #{ruby}")

    stub("ruby", %(echo "ruby $*"))
    output, status = setup("--skip-server")
    expect(status).to be_success
    expect(output).to eq("ruby #{Rails.root.join('bin/setup.rb')} --skip-server\n")
  end

  {
    "mise with its shell hook" => [ { "mise" => "exit 0" }, { "MISE_SHELL" => "bash" } ],
    "mise without its shell hook" => [ { "mise" => "exit 0" }, {} ],
    "asdf with its Ruby plugin" => [ { "asdf" => %([ "$1" = plugin ] && printf 'nodejs\\nruby\\n') }, {} ],
    "asdf without its Ruby plugin" => [ { "asdf" => %([ "$1" = plugin ] && printf 'nodejs\\n') }, {} ],
    "asdf with its shims on PATH" => [ { "asdf" => "exit 0" }, { "PATH" => :asdf_shims } ],
    "rbenv with its shell hook" => [ { "rbenv" => "exit 0" }, { "RBENV_SHELL" => "zsh" } ],
    "rbenv without its shell hook" => [ { "rbenv" => "exit 0" }, {} ],
    "chruby" => [ {}, { "RUBY_ROOT" => "/opt/rubies/ruby-3.3.6" } ],
    "no version manager" => [ {}, { "SHELL" => "/bin/zsh" } ],
    "no version manager on macOS" => [ { "uname" => "echo Darwin" }, {} ]
  }.each do |name, (stubs, variables)|
    it "gives the same Ruby install command and note as Preflight for #{name}" do
      stub("uname", "echo Linux")
      stubs.each { |command, script| stub(command, script) }
      env = machine(variables.transform_values { |value| value == :asdf_shims ? "#{@bin}:#{@bin}/.asdf/shims" : value })

      hint = preflight_hint(env)
      expect(hint.title).to eq("Ruby #{ruby} is needed; this is Ruby 0.")
      output, = setup(env: env)
      expect(output).to eq(<<~TEXT)
        bin/setup needs Ruby #{ruby}, and there is no working ruby on PATH. Install it with:

          #{hint.fix}

        #{[ hint.note, 'Then run bin/setup again.' ].compact.join("\n")}
      TEXT
    end
  end
end
