# Tells the main checkout apart from a linked git worktree made by bin/branch.
# A linked worktree has a `.git` file pointing at the main repository; the main
# checkout has a `.git` directory.
module BranchWorktree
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
end
