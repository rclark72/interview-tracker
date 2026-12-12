require "fileutils"
require "open3"
require "socket"
require_relative "branch_worktree"

# One development environment per git branch: a worktree beside the main
# checkout, a copy of main's database, a web and Redis port pair, and a Caddy
# site at https://<slug>.localhost. bin/branch is the command line for it.
#
# It can also adopt a linked worktree something else made (Claude Code's
# .claude/worktrees, a plain `git worktree add`): see DevBranch.here. Such a
# worktree gets the same ports, database and site, but `down` leaves the
# worktree itself to whatever made it.
#
# State outside the worktree lives in ~/.config/interview-tracker:
#   ports/<slug>   the web port (Redis uses web + 1)
#   caddy/<slug>.caddy   the site block
#   Caddyfile      imports caddy/*.caddy (unless CADDYFILE points elsewhere)
class DevBranch
  class Error < StandardError; end

  FIRST_PORT = 3100
  PORT_STEP = 10
  DATABASE = "storage/development.sqlite3".freeze
  PID_FILE = "tmp/pids/branch.pid".freeze
  STOP_TIMEOUT = 20

  def self.slug(name)
    slug = name.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
    raise Error, "#{name.inspect} has no letters or digits to make a hostname from" if slug.empty?

    slug
  end

  # The main checkout is the first entry `git worktree list` prints, whichever
  # worktree bin/branch is run from.
  def self.main_root(from: Dir.pwd)
    out, status = Open3.capture2("git", "-C", from, "worktree", "list", "--porcelain")
    raise Error, "not inside a git repository" unless status.success?

    out[/\Aworktree (.+)$/, 1]
  end

  # The linked worktree `from` is in, whoever made it, named after the branch
  # it has checked out.
  def self.here(from: Dir.pwd, **options)
    root, status = Open3.capture2("git", "-C", from, "rev-parse", "--show-toplevel")
    raise Error, "not inside a git repository" unless status.success?

    root = root.strip
    raise Error, "#{root} is the main checkout; name a branch" unless BranchWorktree.linked?(root)

    head = Open3.capture2("git", "-C", root, "rev-parse", "--abbrev-ref", "HEAD").first.strip
    raise Error, "#{root} has no branch checked out; check one out first" if head.empty? || head == "HEAD"

    new(head, main_root: main_root(from: root), worktree: root, **options)
  end

  attr_reader :name, :slug, :main_root, :config_dir

  def initialize(name, main_root:, worktree: nil, config_dir: File.expand_path("~/.config/interview-tracker"),
                 caddyfile: ENV["CADDYFILE"], out: $stdout)
    @name = name
    @worktree = worktree
    @slug = self.class.slug(name)
    @main_root = main_root
    @config_dir = config_dir
    @caddyfile = caddyfile
    @out = out
  end

  def worktree = @worktree || own_worktree
  def own_worktree = File.expand_path("../#{File.basename(main_root)}-wt/#{slug}", main_root)
  # bin/branch made this worktree, so `down` removes it.
  def own_worktree? = File.expand_path(worktree) == own_worktree
  def hostname = "#{slug}.localhost"
  def ports_dir = File.join(config_dir, "ports")
  def caddy_dir = File.join(config_dir, "caddy")
  def caddyfile = @caddyfile || File.join(config_dir, "Caddyfile")
  def port_file = File.join(ports_dir, slug)
  def site_file = File.join(caddy_dir, "#{slug}.caddy")
  def pid_file = File.join(worktree, PID_FILE)

  # Creates what is missing and returns the env the processes should start
  # with. The caller (bin/branch) then execs foreman in the worktree.
  def up
    raise Error, "#{name} is already up (pid #{running_pid}). Stop it first." if running_pid

    if File.directory?(worktree)
      check_worktree_branch
    else
      add_worktree
    end
    seed_database unless File.exist?(File.join(worktree, DATABASE))
    port = claim_port
    File.write(File.join(worktree, ".env"), env_file(port))
    write_site(port)
    prepare_database
    say "#{name} is at https://#{hostname} (or http://#{hostname}:#{port})"
    port
  end

  def down(force: false)
    stop
    if !own_worktree?
      say "Kept #{worktree}: bin/branch did not make it, so remove it the way it was made."
    elsif File.directory?(worktree)
      args = [ "worktree", "remove", worktree ]
      args << "--force" if force
      unless git(*args)
        raise Error, "git kept #{worktree}: it has uncommitted changes. " \
                     "Commit or stash them, or run `bin/branch down --force #{name}` to discard them."
      end
      FileUtils.rm_rf(worktree) # files the app wrote after git let go, such as tmp/cache
    end
    git("worktree", "prune")
    FileUtils.rm_f([ site_file, port_file ])
    reload_caddy
    say "#{name} is down. The git branch is kept."
  end

  def reseed
    raise Error, "no worktree for #{name}; run `bin/branch up #{name}` first" unless File.directory?(worktree)
    raise Error, "#{name} is running (pid #{running_pid}). Stop it first." if running_pid

    seed_database
    prepare_database
    say "#{name} has a fresh copy of main's database."
  end

  def record_pid(pid)
    FileUtils.mkdir_p(File.dirname(pid_file))
    File.write(pid_file, "#{pid}\n")
  end

  def running_pid
    pid = File.read(pid_file).to_i
    return nil unless pid.positive?

    Process.kill(0, pid)
    pid
  rescue Errno::ENOENT, Errno::ESRCH
    nil
  rescue Errno::EPERM
    pid
  end

  def env_file(port)
    <<~ENV
      # Written by bin/branch for #{name}. Rewritten on every `bin/branch up`.
      PORT=#{port}
      REDIS_PORT=#{port + 1}
      REDIS_URL=redis://127.0.0.1:#{port + 1}/0
    ENV
  end

  def site_block(port)
    "#{hostname} {\n\treverse_proxy 127.0.0.1:#{port}\n}\n"
  end

  # Keeps the branch's port if it has one and it is free; otherwise takes the
  # first block of PORT_STEP that no other branch holds and nothing listens on.
  def claim_port
    FileUtils.mkdir_p(ports_dir)
    current = File.read(port_file).to_i if File.exist?(port_file)
    return current if current&.positive? && port_pair_free?(current)

    taken = Dir.glob(File.join(ports_dir, "*")).reject { |f| f == port_file }.map { |f| File.read(f).to_i }
    port = FIRST_PORT
    port += PORT_STEP while taken.include?(port) || !port_pair_free?(port)
    File.write(port_file, "#{port}\n")
    port
  end

  private

  def say(message) = @out.puts(message)

  def git(*args) = system("git", "-C", main_root, *args)

  def add_worktree
    FileUtils.mkdir_p(File.dirname(worktree))
    created =
      if git("show-ref", "--verify", "--quiet", "refs/heads/#{name}")
        git("worktree", "add", worktree, name)
      elsif git("show-ref", "--verify", "--quiet", "refs/remotes/origin/#{name}")
        git("worktree", "add", "--track", "-b", name, worktree, "origin/#{name}")
      else
        say "Creating branch #{name} from the main checkout's HEAD."
        git("worktree", "add", "-b", name, worktree)
      end
    raise Error, "git could not add a worktree for #{name}" unless created
  end

  def check_worktree_branch
    unless File.file?(File.join(worktree, ".git"))
      raise Error, "#{worktree} exists but is not a git worktree. Remove it, then run up again."
    end

    head, = Open3.capture2("git", "-C", worktree, "rev-parse", "--abbrev-ref", "HEAD")
    return if head.strip == name

    raise Error, "#{worktree} has #{head.strip} checked out, not #{name}"
  end

  def seed_database
    source = File.join(main_root, DATABASE)
    target = File.join(worktree, DATABASE)
    FileUtils.mkdir_p(File.dirname(target))
    FileUtils.rm_f(Dir.glob("#{target}*"))
    unless File.exist?(source)
      say "Main has no #{DATABASE} yet; #{name} starts with an empty database."
      return
    end

    require "sqlite3"
    SQLite3::Database.new(source, readonly: true) do |db|
      db.execute("VACUUM INTO ?", [ target ])
    end
  end

  def prepare_database
    in_worktree("bundle check >/dev/null || bundle install") or raise Error, "bundle install failed"
    in_worktree("bin/rails", "db:prepare") or raise Error, "bin/rails db:prepare failed"
  end

  def in_worktree(*cmd)
    with_app_env { system(*cmd, chdir: worktree) }
  end

  # bin/branch runs under the main checkout's bundle; commands in the worktree
  # need their own.
  def with_app_env(&block)
    defined?(Bundler) ? Bundler.with_unbundled_env(&block) : yield
  end

  # foreman passes TERM only to its direct children, the `sh -c` wrappers, so
  # web, Sidekiq and Redis would outlive it. Signal the whole process tree.
  def stop
    pid = running_pid or return
    say "Stopping #{name} (pid #{pid})."
    tree = process_tree(pid)
    signal("TERM", tree)
    deadline = Time.now + STOP_TIMEOUT
    sleep 0.2 while tree.any? { |p| alive?(p) } && Time.now < deadline
    signal("KILL", tree.select { |p| alive?(p) })
  end

  def process_tree(root)
    children = Hash.new { |h, k| h[k] = [] }
    `ps -A -o pid= -o ppid=`.each_line do |line|
      child, parent = line.split.map(&:to_i)
      children[parent] << child
    end
    tree = [ root ]
    tree.each { |p| tree.concat(children[p]) }
    tree
  end

  def signal(sig, pids)
    pids.each do |p|
      Process.kill(sig, p)
    rescue Errno::ESRCH
      nil
    end
  end

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def write_site(port)
    FileUtils.mkdir_p(caddy_dir)
    File.write(site_file, site_block(port))
    reload_caddy
  end

  def reload_caddy
    unless system("command -v caddy >/dev/null 2>&1")
      say "Caddy is not installed, so only the http://#{hostname}:<port> address works."
      return
    end
    write_caddyfile
    return if system("caddy", "reload", "--config", caddyfile, "--adapter", "caddyfile", err: File::NULL, out: File::NULL)
    return if system("caddy", "start", "--config", caddyfile, "--adapter", "caddyfile", err: File::NULL, out: File::NULL)

    say "Caddy did not reload. Check `caddy validate --config #{caddyfile}`; " \
        "http://#{hostname}:<port> works without it."
  end

  def write_caddyfile
    return if @caddyfile || File.exist?(caddyfile)

    File.write(caddyfile, "import #{caddy_dir}/*.caddy\n")
  end

  def port_pair_free?(port)
    [ port, port + 1 ].all? do |p|
      TCPServer.new("127.0.0.1", p).close
      true
    rescue Errno::EADDRINUSE, Errno::EACCES
      false
    end
  end
end
