require "rails_helper"

RSpec.describe EncryptionKeysFile do
  around do |example|
    Dir.mktmpdir { |dir| @dir = dir; example.run }
  end

  let(:path) { File.join(@dir, "interview-tracker", "encryption.env") }

  it "writes the three keys with mode 600" do
    expect(described_class.create(path)).to be(true)

    expect(File.stat(path).mode & 0o777).to eq(0o600)
    keys = described_class.read(path)
    expect(keys.keys).to contain_exactly(:primary_key, :deterministic_key, :key_derivation_salt)
    expect(keys.values).to all(match(/\A[[:alnum:]]{32}\z/))
    expect(keys.values.uniq.size).to eq(3)
  end

  it "never replaces keys that already exist" do
    described_class.create(path)
    first = described_class.read(path)

    expect(described_class.create(path)).to be(false)
    expect(described_class.read(path)).to eq(first)
  end

  it "reads nothing when the file is missing" do
    expect(described_class.read(path)).to be_nil
  end

  it "complains when a key is missing" do
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=abc\n")

    expect { described_class.read(path) }.to raise_error(KeyError, /DETERMINISTIC_KEY/)
  end

  it "lives under the user's config folder by default" do
    expect(described_class.default_path).to end_with("interview-tracker/encryption.env")
  end
end
