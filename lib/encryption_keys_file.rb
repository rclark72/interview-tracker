require "fileutils"
require "securerandom"

# The three Active Record encryption keys live in one file outside every
# checkout, so the main checkout and every branch worktree share them.
# bin/setup writes the file once; the app reads it at boot. Specs never
# touch it and use fixed test-only keys instead.
module EncryptionKeysFile
  NAMES = {
    primary_key: "ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY",
    deterministic_key: "ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY",
    key_derivation_salt: "ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"
  }.freeze

  module_function

  def default_path
    config_home = ENV.fetch("XDG_CONFIG_HOME", File.join(Dir.home, ".config"))
    File.join(config_home, "interview-tracker", "encryption.env")
  end

  # Writes fresh keys to path unless the file already exists. Returns true
  # when it wrote the file. Never replaces existing keys: losing them means
  # re-entering every saved secret.
  def create(path = default_path)
    return false if File.exist?(path)

    FileUtils.mkdir_p(File.dirname(path), mode: 0o700)
    lines = NAMES.values.map { |name| "#{name}=#{SecureRandom.alphanumeric(32)}\n" }
    File.open(path, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |file| file.write(lines.join) }
    true
  end

  # Returns { primary_key:, deterministic_key:, key_derivation_salt: }, or
  # nil when the file is missing.
  def read(path = default_path)
    return nil unless File.exist?(path)

    values = File.readlines(path, chomp: true).filter_map do |line|
      next if line.strip.empty? || line.start_with?("#")
      line.split("=", 2)
    end.to_h

    NAMES.transform_values { |name| values.fetch(name) { raise KeyError, "#{name} missing from #{path}" } }
  end
end
