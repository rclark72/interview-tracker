# The Ruby part of bin/setup, which runs it once a working ruby is on PATH.
# Preflight comes first and needs nothing but Ruby itself, so a wrong Ruby or a
# missing Redis is reported before bundle install fails less helpfully.
require_relative "../lib/preflight"

APP_ROOT = File.expand_path("..", __dir__)
skip_server = ARGV.include?("--skip-server")
reset = ARGV.include?("--reset")

problems = Preflight.new(root: APP_ROOT, check_web_port: !skip_server).report
abort problems if problems

require "fileutils"
require_relative "../lib/encryption_keys_file"
require_relative "../lib/dev_server"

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
  system! "bin/rails db:reset" if reset

  puts "\n== Removing old logs and tempfiles =="
  system! "bin/rails log:clear tmp:clear"

  unless skip_server
    puts "\n== Starting development server =="
    $stdout.flush # before bin/dev's output
    exit DevServer.new(command: "bin/dev", port: Integer(ENV.fetch("PORT", "3000"))).run
  end
end
