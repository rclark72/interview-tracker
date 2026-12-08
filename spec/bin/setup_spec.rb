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

  def setup(*args)
    env = { "PATH" => @bin, "HOME" => @bin, "SHELL" => "/bin/bash", "RUBY_ROOT" => nil, "MISE_SHELL" => nil }
    Open3.capture2e(env, "/bin/sh", Rails.root.join("bin/setup").to_s, *args, unsetenv_others: false)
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
end
