require "spec_helper"
require "pathname"

# A comment that names a doc is a pointer the next reader follows. It must lead somewhere on main,
# not to a file on another branch or one that was renamed.
ROOT = Pathname(__dir__).join("../..").expand_path unless defined?(ROOT)

RSpec.describe "Docs named in the code" do
  # A path under docs/ or a top-level doc such as README.md, not part of a URL path.
  DOC_PATH = %r{(?<![\w/.-])((?:docs/[\w./-]+|[A-Z][A-Z_]+)\.md)\b}

  it "all exist" do
    files = ROOT.glob("{app,bin,config,db,lib,spec}/**/*.{rb,erb,yml,rake}") +
      ROOT.glob("bin/*")
    missing = files.uniq.select(&:file?).flat_map do |path|
      path.read(encoding: "UTF-8").scan(DOC_PATH).flatten.reject { |doc| ROOT.join(doc).exist? }
        .map { |doc| "#{path.relative_path_from(ROOT)}: #{doc}" }
    end

    expect(missing.uniq).to be_empty, "These docs don't exist on this branch:\n#{missing.uniq.join("\n")}"
  end
end
