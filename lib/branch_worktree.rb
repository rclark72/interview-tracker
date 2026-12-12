# Tells the main checkout apart from a linked git worktree, whether bin/branch,
# Claude Code or a plain `git worktree add` made it. A linked worktree has a
# `.git` file pointing at the main repository; the main checkout has a `.git`
# directory.
module BranchWorktree
  class NoPorts < StandardError; end

  module_function

  def linked?(root)
    File.file?(File.join(root.to_s, ".git"))
  end

  # foreman reads the `.env` bin/branch writes, but `bin/rails console` and
  # `runner` do not. Without this they would reach the main checkout's Redis
  # on the default port. Variables already set win.
  def load_env(root, env: ENV)
    path = File.join(root.to_s, ".env")
    return unless linked?(root) && File.file?(path)

    File.foreach(path) do |line|
      key, value = line.strip.split("=", 2)
      next if value.nil? || key.start_with?("#")

      env[key] = value unless env.key?(key)
    end
  end

  # Where Sidekiq and the app reach Redis. REDIS_URL wins, then REDIS_PORT (bin/branch writes
  # both to a linked worktree's .env, which load_env has read by now).
  #
  # With neither set, the main checkout uses its Redis on 6379. A linked worktree with no .env
  # yet (made by Claude Code or `git worktree add`, never run through bin/dev or bin/branch up)
  # would reach that same Redis: a job queued from its `bin/rails console` would be run by the
  # main checkout's Sidekiq against main's database. Specs boot this too (test: true) but never
  # connect, since Sidekiq runs in fake mode.
  def redis_url(root, env: ENV, test: false)
    return env["REDIS_URL"] if env["REDIS_URL"]
    return "redis://127.0.0.1:#{env["REDIS_PORT"]}/0" if env["REDIS_PORT"]

    if linked?(root) && !test
      raise NoPorts, "#{root} is a linked worktree with no ports of its own yet, so it would share the " \
                     "main checkout's Redis. Run bin/dev, or bin/branch up --no-start, in it first."
    end

    "redis://127.0.0.1:6379/0"
  end
end
