require "rails_helper"
require "tmpdir"

RSpec.describe BranchWorktree do
  def checkout(linked:)
    root = Dir.mktmpdir
    linked ? File.write(File.join(root, ".git"), "gitdir: elsewhere\n") : Dir.mkdir(File.join(root, ".git"))
    root
  end

  describe ".redis_url" do
    it "takes REDIS_URL, then REDIS_PORT, in any checkout" do
      [ true, false ].each do |linked|
        root = checkout(linked:)
        expect(described_class.redis_url(root, env: { "REDIS_URL" => "redis://h:1/2", "REDIS_PORT" => "3101" }))
          .to eq("redis://h:1/2")
        expect(described_class.redis_url(root, env: { "REDIS_PORT" => "3101" })).to eq("redis://127.0.0.1:3101/0")
      end
    end

    it "uses Redis's own port in the main checkout" do
      expect(described_class.redis_url(checkout(linked: false), env: {})).to eq("redis://127.0.0.1:6379/0")
    end

    it "refuses to share main's Redis from a linked worktree with no ports, except in specs" do
      root = checkout(linked: true)
      expect { described_class.redis_url(root, env: {}) }.to raise_error(described_class::NoPorts, /bin\/dev/)
      expect(described_class.redis_url(root, env: {}, test: true)).to eq("redis://127.0.0.1:6379/0")
    end
  end
end
