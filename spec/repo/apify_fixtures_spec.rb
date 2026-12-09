require "spec_helper"
require "pathname"
require "tmpdir"

# The Apify fixtures start as real LinkedIn records, scrubbed by script/scrub_apify_record. A
# LinkedIn URL that isn't a fixture- one means a real person's record went in unscrubbed. See
# "Specs" in docs/contact-profiles-spec.md.
ROOT = Pathname(__dir__).join("../..").expand_path unless defined?(ROOT)

RSpec.describe "Apify fixtures" do
  LINKEDIN_URL = %r{(?:https?://)?(?:[\w-]+\.)*(?:linkedin\.com|licdn\.com)[^\s"'<>\\]*}i
  FIXTURE_URL = %r{\A(?:https?://)?(?:www\.)?linkedin\.com/(?:in|company|school)/fixture-[\w-]*/?\z}i

  def unscrubbed_urls(dir)
    Pathname(dir).glob("**/*").select(&:file?).flat_map do |path|
      path.read(encoding: "UTF-8").scan(LINKEDIN_URL).grep_v(FIXTURE_URL)
        .map { |url| "#{path.relative_path_from(dir)}: #{url}" }
    end
  end

  it "have only fixture- LinkedIn URLs" do
    found = unscrubbed_urls(ROOT.join("spec/fixtures/files/apify"))

    expect(found).to be_empty,
      "Run these through script/scrub_apify_record before committing them:\n#{found.join("\n")}"
  end

  it "catches a real-looking URL planted among fixture- ones" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "profile.json"), <<~JSON)
        {"linkedinUrl": "https://www.linkedin.com/in/fixture-1/",
         "companyLinkedinUrl": "https://www.linkedin.com/company/fixture-company-1/",
         "moreProfiles": [{"linkedinUrl": "https://www.linkedin.com/in/pat-sample-4821"}],
         "photo": "https://media.licdn.com/dms/image/invented/pat.jpg"}
      JSON

      expect(unscrubbed_urls(dir)).to eq([
        "profile.json: https://www.linkedin.com/in/pat-sample-4821",
        "profile.json: https://media.licdn.com/dms/image/invented/pat.jpg"
      ])
    end
  end

  it "passes when there are no fixtures yet" do
    Dir.mktmpdir do |dir|
      expect(unscrubbed_urls(File.join(dir, "missing"))).to be_empty
      expect(unscrubbed_urls(dir)).to be_empty
    end
  end
end
