require "spec_helper"
require "json"
require "open3"
require "tmpdir"

# The script Robert runs on real Apify records before they become fixtures. The record here is
# invented, in the shape of the Full profile record in docs/contact-profiles-spec.md section 12.
RSpec.describe "script/scrub_apify_record" do
  SCRIPT = File.expand_path("../../script/scrub_apify_record", __dir__)

  let(:profile) do
    {
      "id" => "ACoAAInvented1",
      "publicIdentifier" => "pat-sample-4821",
      "linkedinUrl" => "https://www.linkedin.com/in/pat-sample-4821/",
      "firstName" => "Pat",
      "lastName" => "S.",
      "headline" => "Recruiter at Sampleco",
      "about" => "",
      "connectionsCount" => 500,
      "openToWork" => false,
      "pronoun" => nil,
      "photo" => "https://media.licdn.com/dms/image/invented/pat.jpg",
      "location" => { "linkedinText" => "Springfield, Ohio", "parsed" => { "countryCode" => "US" } },
      "experience" => [
        {
          "position" => "Recruiter",
          "companyName" => "Sampleco",
          "companyLinkedinUrl" => "https://www.linkedin.com/company/sampleco/",
          "companyId" => "7654321",
          "employmentType" => "Full-time",
          "workplaceType" => "Hybrid",
          "duration" => "3 yrs 9 mos",
          "startDate" => { "month" => "Mar", "year" => 2023, "text" => "Mar 2023" },
          "endDate" => { "text" => "Present" }
        },
        {
          "position" => "Coordinator",
          "companyName" => "Sampleco",
          "companyLinkedinUrl" => "https://www.linkedin.com/company/sampleco/",
          "employmentType" => "Contract",
          "workplaceType" => "Remote",
          "duration" => "less than a year",
          "startDate" => { "month" => "Jan", "year" => 2022, "text" => "Jan 2022" },
          "endDate" => { "month" => "Feb", "year" => 2023, "text" => "Feb 2023" }
        }
      ],
      "skills" => [ { "name" => "Sourcing", "positions" => [ "2 experiences at Sampleco" ] } ],
      "moreProfiles" => [
        { "firstName" => "Lee", "lastName" => "Other", "linkedinUrl" => "https://www.linkedin.com/in/lee-other" },
        { "firstName" => "Kim", "lastName" => "Third", "linkedinUrl" => "https://www.linkedin.com/in/kim-third" },
        { "firstName" => "Ash", "lastName" => "Fourth", "linkedinUrl" => "https://www.linkedin.com/in/ash-fourth" }
      ]
    }
  end

  def scrub(records)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "record.json")
      File.write(path, JSON.generate(records))
      out, err, status = Open3.capture3(SCRIPT, path)
      raise "scrub failed: #{err}" unless status.success?

      out
    end
  end

  def strings(value)
    case value
    when Hash then value.values.flat_map { |v| strings(v) }
    when Array then value.flat_map { |v| strings(v) }
    when String then [ value ]
    else []
    end
  end

  # Every key, the type of every value and the length of every array, with strings left out.
  def shape(value)
    case value
    when Hash then value.transform_values { |v| shape(v) }
    when Array then value.map { |v| shape(v) }
    else value.class
    end
  end

  it "keeps the record's shape and leaves none of its words" do
    scrubbed = JSON.parse(scrub(profile))

    expect(shape(scrubbed.except("moreProfiles"))).to eq(shape(profile.except("moreProfiles")))
    expect(strings(scrubbed).join(" ")).not_to match(/Pat|Sampleco|Recruiter|Coordinator|Springfield|Sourcing|sample-4821|licdn|7654321/)
  end

  it "keeps the employment type, workplace type and dates as they were" do
    jobs = JSON.parse(scrub(profile))["experience"]

    expect(jobs.map { |job| job.values_at("employmentType", "workplaceType") })
      .to eq([ %w[Full-time Hybrid], %w[Contract Remote] ])
    expect(jobs.map { |job| [ job["duration"], job["startDate"], job["endDate"] ] }).to eq([
      [ "3 yrs 9 mos", { "month" => "Mar", "year" => 2023, "text" => "Mar 2023" }, { "text" => "Present" } ],
      [ "less than a year", { "month" => "Jan", "year" => 2022, "text" => "Jan 2022" },
        { "month" => "Feb", "year" => 2023, "text" => "Feb 2023" } ]
    ])
  end

  it "gives the same text the same invented text everywhere, and different text different text" do
    jobs = JSON.parse(scrub(profile))["experience"]

    expect(jobs.map { |job| job["companyName"] }.uniq.size).to eq(1)
    expect(jobs.map { |job| job["position"] }.uniq.size).to eq(2)
  end

  it "keeps a last name hidden down to an initial as an initial" do
    scrubbed = JSON.parse(scrub(profile))

    expect(scrubbed["lastName"]).to match(/\A[A-Z]\.\z/)
    expect(scrubbed["lastName"]).not_to eq("S.")
  end

  it "turns LinkedIn URLs into fixture- ones that still match the public identifier" do
    scrubbed = JSON.parse(scrub(profile))

    expect(scrubbed.values_at("publicIdentifier", "linkedinUrl"))
      .to eq([ "fixture-1", "https://www.linkedin.com/in/fixture-1/" ])
    expect(scrubbed["experience"].map { |job| job["companyLinkedinUrl"] }.uniq)
      .to eq([ "https://www.linkedin.com/company/fixture-company-1/" ])
    expect(scrubbed["photo"]).to eq("https://example.com/fixture-1.jpg")
  end

  it "shrinks people also viewed to two invented stubs" do
    stubs = JSON.parse(scrub(profile))["moreProfiles"]

    expect(stubs.size).to eq(2)
    expect(stubs.map(&:keys)).to all(eq(%w[firstName lastName linkedinUrl]))
    expect(stubs.map { |stub| stub["linkedinUrl"] }).to all(start_with("https://www.linkedin.com/in/fixture-"))
    expect(strings(stubs).join(" ")).not_to match(/Lee|Kim|Other|Third|lee-|kim-/)
  end

  it "scrubs an array of search records, the same way every time" do
    search = [
      { "id" => "ACoAAOne", "linkedinUrl" => "https://www.linkedin.com/in/pat-sample-4821",
        "name" => "Pat Sample", "position" => "Recruiter at Sampleco",
        "location" => { "linkedinText" => "Springfield, Ohio" }, "photo" => nil },
      { "id" => "ACoAATwo", "linkedinUrl" => "https://www.linkedin.com/in/pat-sample-77",
        "name" => "Pat Sample", "position" => "Chef", "location" => { "linkedinText" => "Leeds" },
        "photo" => "https://media.licdn.com/dms/image/invented/other.jpg" }
    ]

    scrubbed = JSON.parse(scrub(search))

    expect(shape(scrubbed)).to eq(shape(search))
    expect(scrubbed.map { |record| record["linkedinUrl"] })
      .to eq(%w[https://www.linkedin.com/in/fixture-1 https://www.linkedin.com/in/fixture-2])
    expect(scrubbed.map { |record| record["name"] }.uniq.size).to eq(1)
    expect(strings(scrubbed).join(" ")).not_to match(/Pat|Sample|Chef|Leeds|licdn/)
    expect(scrub(search)).to eq(scrub(search))
  end

  it "says how to use it when not given one file" do
    _out, err, status = Open3.capture3(SCRIPT)

    expect(status).not_to be_success
    expect(err).to include("usage: script/scrub_apify_record")
  end
end
