# frozen_string_literal: true

module SampleFetcher
  class Error < StandardError; end

  # Where the labelled samples live, from SAMPLES_DIR. It must sit outside any git repository so
  # real email is never committed. Plain Ruby with no other requires, so the app's replay command
  # shares this check.
  module SamplesDir
    DEFAULT = "~/interview-tracker-samples"

    module_function

    def resolve(env = ENV)
      dir = File.expand_path(env.fetch("SAMPLES_DIR", DEFAULT))
      if (repo = enclosing_git_repo(dir))
        raise Error, "#{dir} is inside the git repository #{repo}. Pick a folder outside any repo so emails are never committed."
      end

      dir
    end

    def enclosing_git_repo(dir)
      path = dir
      loop do
        return path if File.exist?(File.join(path, ".git"))

        parent = File.dirname(path)
        return nil if parent == path

        path = parent
      end
    end
  end
end
