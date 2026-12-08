require "spec_helper"
require "pathname"
require "ripper"
require "erb"

# User-facing copy speaks the language of GLOSSARY.md. Each word below is one of its _Avoid_ words
# that has turned up in copy before or would read as a different thing to the owner. Words that are
# also everyday code or copy ("job", "step", "account") are left to review.
ROOT = Pathname(__dir__).join("../..").expand_path unless defined?(ROOT)

RSpec.describe "Copy in the app" do
  AVOIDED = {
    "mailbox" => "Inbox (a mailbox is a folder inside an Inbox)",
    "mailboxes" => "Inboxes",
    "demo mode" => "the Demo",
    "sample data" => "the Demo",
    "seed data" => "the Demo",
    "dedupe" => "merge",
    "auto-dedupe" => "Automatic merge",
    "auto-link" => "Automatic merge",
    "enrichment" => "Company profile",
    "employer" => "Company",
    "initial sync" => "Backfill",
    "silence window" => "the Glossary's word for it",
    "job listing" => "Role"
  }.freeze

  # The text the owner can read: every string literal and every bit of template text. Strings that
  # are bare identifiers ("employer" as a column name) are code, not copy.
  def copy_in(path)
    source = path.extname == ".erb" ? ERB.new(path.read(encoding: "UTF-8")).src : path.read(encoding: "UTF-8")
    Ripper.lex(source).filter_map { |(_, type, token)| token if type == :on_tstring_content }
      .reject { |text| text.match?(/\A[a-z_]+\z/) }
  end

  it "uses the Glossary's words, not the ones it says to avoid" do
    # The extraction prompt talks to the LLM in the email's own words, not to the owner.
    files = ROOT.glob("app/{views,helpers,controllers,models,jobs,services}/**/*.{rb,erb}")
      .reject { |path| path.to_s.include?("/app/services/extraction/") }
    found = files.flat_map do |path|
      copy_in(path).flat_map do |text|
        AVOIDED.filter_map do |word, instead|
          "#{path.relative_path_from(ROOT)}: \"#{word}\" (say #{instead})" if text.match?(/\b#{Regexp.escape(word)}\b/i)
        end
      end
    end

    expect(found.uniq).to be_empty, "Copy uses words GLOSSARY.md says to avoid:\n#{found.uniq.join("\n")}"
  end
end
