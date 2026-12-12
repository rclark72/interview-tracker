require "rails_helper"
require "tmpdir"

RSpec.describe DevBranch do
  around do |example|
    Dir.mktmpdir do |dir|
      @tmp = dir
      example.run
    end
  end

  let(:main_root) { File.join(@tmp, "interview-tracker") }
  let(:config_dir) { File.join(@tmp, "config") }
  let(:out) { StringIO.new }

  def branch(name = "feature/Sync-Now")
    described_class.new(name, main_root: main_root, config_dir: config_dir, out: out)
  end

  describe ".slug" do
    it "makes a hostname label from a branch name" do
      expect(described_class.slug("claude/Fix_Safari export")).to eq("claude-fix-safari-export")
    end

    it "refuses a name with nothing usable" do
      expect { described_class.slug("//") }.to raise_error(DevBranch::Error)
    end
  end

  it "puts the worktree beside the main checkout" do
    expect(branch.worktree).to eq(File.join(@tmp, "interview-tracker-wt", "feature-sync-now"))
    expect(branch.hostname).to eq("feature-sync-now.localhost")
  end

  it "writes the env and Caddy site for its ports" do
    expect(branch.env_file(3110)).to include("PORT=3110\n", "REDIS_PORT=3111\n",
                                             "REDIS_URL=redis://127.0.0.1:3111/0\n")
    expect(branch.site_block(3110)).to eq("feature-sync-now.localhost {\n\treverse_proxy 127.0.0.1:3110\n}\n")
  end

  describe "#claim_port" do
    before { allow_any_instance_of(described_class).to receive(:port_pair_free?).and_return(true) }

    it "takes the first block no other branch holds and keeps it" do
      FileUtils.mkdir_p(File.join(config_dir, "ports"))
      File.write(File.join(config_dir, "ports", "other"), "3100\n")

      expect(branch.claim_port).to eq(3110)
      expect(branch.claim_port).to eq(3110)
      expect(branch("another").claim_port).to eq(3120)
    end

    it "skips ports something else is listening on" do
      allow_any_instance_of(described_class).to receive(:port_pair_free?) { |_, port| port != 3100 }

      expect(branch.claim_port).to eq(3110)
    end
  end

  describe "up, reseed and down", :git do
    let(:caddy_log) { File.join(@tmp, "caddy.log") }

    around do |example|
      bin = File.join(@tmp, "bin")
      FileUtils.mkdir_p(bin)
      File.write(File.join(bin, "caddy"), "#!/bin/sh\necho \"$@\" >> #{caddy_log}\n")
      File.chmod(0o755, File.join(bin, "caddy"))
      original = ENV["PATH"]
      ENV["PATH"] = "#{bin}:#{original}"
      example.run
    ensure
      ENV["PATH"] = original
    end

    before do
      FileUtils.mkdir_p(File.join(main_root, "storage"))
      run_git = ->(*args) { system("git", "-C", main_root, *args, out: File::NULL, err: File::NULL, exception: true) }
      run_git.call("init", "-q", "-b", "main")
      File.write(File.join(main_root, ".gitignore"), "/storage/*\n.env\n")
      run_git.call("add", ".")
      run_git.call("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-qm", "init")
      SQLite3::Database.new(File.join(main_root, DevBranch::DATABASE)) do |db|
        db.execute("CREATE TABLE notes (body TEXT)")
        db.execute("INSERT INTO notes VALUES ('from main')")
      end
      allow_any_instance_of(described_class).to receive(:prepare_database)
      allow_any_instance_of(described_class).to receive(:port_pair_free?).and_return(true)
    end

    def notes(root)
      db = SQLite3::Database.new(File.join(root, DevBranch::DATABASE))
      db.execute("SELECT body FROM notes").flatten
    ensure
      db&.close
    end

    it "builds the environment, reseeds it and leaves nothing behind" do
      b = branch
      expect(b.up).to eq(3100)

      expect(File).to exist(File.join(b.worktree, ".git"))
      expect(BranchWorktree.linked?(b.worktree)).to be(true)
      expect(BranchWorktree.linked?(main_root)).to be(false)
      env = { "PORT" => "9999" }
      BranchWorktree.load_env(b.worktree, env: env)
      expect(env).to eq("PORT" => "9999", "REDIS_PORT" => "3101", "REDIS_URL" => "redis://127.0.0.1:3101/0")
      File.write(File.join(main_root, ".env"), "SECRET=x\n")
      expect(BranchWorktree.load_env(main_root, env: env = {})).to be_nil
      expect(env).to be_empty
      expect(notes(b.worktree)).to eq([ "from main" ])
      expect(File.read(File.join(b.worktree, ".env"))).to include("PORT=3100")
      expect(File.read(b.site_file)).to include("feature-sync-now.localhost")
      expect(File.read(File.join(config_dir, "Caddyfile"))).to eq("import #{config_dir}/caddy/*.caddy\n")
      expect(File.read(caddy_log)).to include("reload --config #{config_dir}/Caddyfile")

      SQLite3::Database.new(File.join(b.worktree, DevBranch::DATABASE)) { |db| db.execute("DELETE FROM notes") }
      b.reseed
      expect(notes(b.worktree)).to eq([ "from main" ])

      b.down
      expect(File).not_to exist(b.worktree)
      expect(File).not_to exist(b.site_file)
      expect(File).not_to exist(b.port_file)
      expect(`git -C #{main_root} worktree list`.lines.size).to eq(1)
      expect(`git -C #{main_root} branch --list feature/Sync-Now`).not_to be_empty
    end

    it "keeps a worktree with uncommitted changes unless forced" do
      b = branch
      b.up
      File.write(File.join(b.worktree, "wip.rb"), "1")

      expect { b.down }.to raise_error(DevBranch::Error, /uncommitted changes/)
      expect(File).to exist(b.worktree)

      b.down(force: true)
      expect(File).not_to exist(b.worktree)
    end

    it "adopts a worktree something else made, and leaves removing it to that" do
      made = File.join(main_root, ".claude", "worktrees", "x")
      system("git", "-C", main_root, "worktree", "add", "-q", "-b", "worktree-x", made, exception: true)

      b = described_class.here(from: File.join(made), config_dir: config_dir, out: out)
      expect(b.name).to eq("worktree-x")
      expect(b.own_worktree?).to be(false)
      expect(b.up).to eq(3100)
      expect(notes(made)).to eq([ "from main" ])
      expect(File.read(File.join(made, ".env"))).to include("REDIS_PORT=3101")

      b.down
      expect(File).to exist(File.join(made, ".git"))
      expect(File).not_to exist(b.port_file)
      expect(File).not_to exist(b.site_file)
    end

    it "only adopts a linked worktree" do
      expect { described_class.here(from: main_root, config_dir: config_dir, out: out) }
        .to raise_error(DevBranch::Error, /main checkout/)
    end

    it "refuses to come up twice" do
      b = branch
      b.up
      b.record_pid(Process.pid)

      expect { b.up }.to raise_error(DevBranch::Error, /already up/)
      expect { b.reseed }.to raise_error(DevBranch::Error, /running/)
      FileUtils.rm_f(b.pid_file)
    end
  end
end
