# The Ruby part of bin/setup, which runs it once a working ruby is on PATH.
# Preflight comes first and needs nothing but Ruby itself, so a wrong Ruby or a
# missing Redis is reported before bundle install fails less helpfully.
require_relative "../lib/preflight"

APP_ROOT = File.expand_path("..", __dir__)
SKIP_SERVER = ARGV.include?("--skip-server")

problems = Preflight.new(root: APP_ROOT, check_web_port: !SKIP_SERVER).report
abort problems if problems

require "fileutils"
require_relative "../lib/encryption_keys_file"

def system!(*args)
  system(*args, exception: true)
end

FileUtils.chdir APP_ROOT do
  # This script is a way to set up or update your development environment automatically.
  # This script is idempotent, so that you can run it at any time and get an expectable outcome.
  # Add necessary setup steps to this file.

  puts "== Installing dependencies =="
  system("bundle check") || system!("bundle install")

  puts "\n== Encryption keys =="
  path = EncryptionKeysFile.default_path
  if EncryptionKeysFile.create(path)
    puts "Wrote new keys to #{path} (mode 600). Back it up: losing it means re-entering saved secrets."
  else
    puts "Using existing keys in #{path}"
  end

  puts "\n== Preparing database =="
  system! "bin/rails db:prepare"
  system! "bin/rails db:reset" if ARGV.include?("--reset")

  puts "\n== Removing old logs and tempfiles =="
  system! "bin/rails log:clear tmp:clear"

  unless SKIP_SERVER
    puts "\n== Starting development server =="
    port = Integer(ENV.fetch("PORT", "3000"))
    $stdout.flush # before bin/dev's output
    server = Process.spawn("bin/dev")
    trap("INT") { } # Ctrl-C reaches bin/dev as well; wait for it to stop.
    trap("TERM") { Process.kill("TERM", server) }

    # Once the web server answers, the last line is where to go next.
    Thread.new do
      sleep 0.5 until Preflight.answering?(port)
      puts "\nOpen http://localhost:#{port} to set up your tracker."
      $stdout.flush
    end
    Process.wait(server)
    exit($?.exitstatus || 1)
  end
end
