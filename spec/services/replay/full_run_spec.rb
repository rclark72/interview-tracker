require "rails_helper"

RSpec.describe Replay::FullRun do
  # Answers like the LLM's, picked by the Email's subject, with __CANDIDATE__ standing for the first
  # candidate Opportunity it is given. Keeps the subject of every call it is asked.
  class ScriptedLlm
    attr_reader :calls, :model

    def initialize(answers, model: "claude-haiku-5-5")
      @answers = answers
      @model = model
      @calls = []
    end

    def provider = Setting::LLM_MODELS.dig(model, :provider)

    def call(instructions:, input:, schema:)
      subject = input[/^Subject: (.*)$/, 1]
      @calls << subject
      answer = @answers.fetch(subject) { raise "no scripted answer for #{subject.inspect}" }
      raise answer if answer.is_a?(LlmClient::Failed)

      answer = JSON.parse(answer.to_json.gsub("__CANDIDATE__", input[/^- id (\d+):/, 1].to_s))

      LlmClient::Answer.new(provider:, model:, content: answer.to_json, parsed: answer,
                            input_tokens: 1_000, output_tokens: 200, duration_ms: 50)
    end
  end

  around do |example|
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{file_fixture('replay')}/.", dir)
      FileUtils.rm_rf(File.join(dir, "replay-runs"))
      @dir = dir
      example.run
    end
  end

  def opening(match: "new", company: "Startup", role: "Engineer", stage: nil, participants: [], interviews: [])
    {
      "match" => { "id" => match, "confidence" => "high" },
      "company" => { "name" => company, "domain" => company && "#{company.downcase}.example" },
      "agency" => { "name" => nil, "domain" => nil },
      "role" => { "title" => role, "level" => nil, "location" => nil, "remote" => nil, "employment_type" => nil,
                  "compensation" => nil, "posting_link" => nil, "other_details" => nil },
      "stage_change" => stage && { "stage" => stage, "supporting_sentence" => "It says so.", "confidence" => "high" },
      "participants" => participants, "interviews" => interviews, "follow_ups" => [], "completed_follow_ups" => []
    }
  end

  def relevant(*openings) = { "relevant" => true, "reason" => "About the owner's candidacy.", "opportunities" => openings }
  def lookalike(reason = "A newsletter.") = { "relevant" => false, "reason" => reason, "opportunities" => [] }

  # g-1 starts the Startup Opportunity, g-2 replies in its thread, g-3 is the same recruiter in a new
  # thread. g-6 is an advice newsletter the prefilter passes. g-4 and g-5 are stopped, g-7 is sent.
  def answers
    {
      "Interview at Startup" => relevant(opening(stage: "screening", participants: [
        { "name" => "Jo Recruiter", "email" => "jo@startup.example", "part" => "recruiter", "works_for" => "Startup" }
      ])),
      "Re: Interview at Startup" => relevant(opening(match: "__CANDIDATE__", interviews: [
        { "id" => "new", "kind" => "technical", "status" => "proposed", "starts_at" => nil, "time_zone" => nil,
          "duration_minutes" => nil, "people" => [ "Sam CTO" ], "confidence" => "medium" }
      ])),
      "Quick update" => relevant(opening(match: "__CANDIDATE__")),
      "Ten tips for your next interview" => lookalike
    }
  end

  def run(llm = ScriptedLlm.new(answers), **options)
    out = StringIO.new
    status = described_class.new(Replay::Samples.new(@dir), llm:, owner_addresses: [ "owner@home.example" ],
                                 out:, **options).run
    [ status, out.string ]
  end

  def append_label(file, eml, label:, thread: "")
    File.binwrite(File.join(@dir, file), eml.gsub("\n", "\r\n"))
    File.open(File.join(@dir, "labels.csv"), "a") { _1.puts("#{file},gmail,#{label},,,,,#{thread},") }
  end

  def row(report, file)
    report.split("## Every Email").last.lines.find { _1.start_with?("| ") && _1.include?(file) }
  end

  it "classifies every sample with the app's own prefilter and LLM call, and reports the misses" do
    llm = ScriptedLlm.new(answers.merge("Quick update" => lookalike("Too vague."),
                                        "Ten tips for your next interview" => relevant(opening(company: "Advice"))))

    status, report = run(llm)
    puts report if ENV["SHOW"]

    expect(status).to eq(0)
    expect(llm.calls).to eq([ "Interview at Startup", "Re: Interview at Startup", "Quick update", "Ten tips for your next interview" ])
    expect(report).to include("Interview Emails: 2 caught, 1 missed", "Lookalikes: 2 stopped, 1 passed")
    expect(report[/## Missed interview Emails.*?\n## /m]).to include("gmail/g-3.eml", "Too vague.")
    expect(report[/## Passed Lookalikes.*?\n## /m]).to include("gmail/g-6.eml")
    expect(report.index("## Missed interview Emails")).to be < report.index("## Passed Lookalikes")
    expect(row(report, "gmail/g-4.eml")).to include("lookalike", "filtered (noise_list)")
    expect(row(report, "gmail/g-7.eml")).to include("sent")
  end

  it "scores company, Role and Stage after each Email, and checks each labelled thread lands on one Opportunity" do
    llm = ScriptedLlm.new(answers.merge("Re: Interview at Startup" => relevant(opening(company: "startup INC.", role: "Software Engineer"))))

    _, report = run(llm)

    expect(report).to include("Company: 3 of 3 right", "Role: 3 of 3 right", "Stage: 2 of 3 right",
                              "Threads on one Opportunity: 1 of 2")
    misses = report[/## Extraction misses.*?\n## /m]
    expect(misses).to include("gmail/g-2.eml", "stage", "screening", "prospect")
    expect(misses).not_to include("gmail/g-1.eml", "gmail/g-3.eml")
    split = report[/## Threads split.*?\n## /m]
    expect(split).to include("t1", "gmail/g-1.eml #1", "gmail/g-2.eml #2")
    expect(split).not_to include("t3")
  end

  it "counts a missed interview Email as wrong on every labelled field" do
    _, report = run(ScriptedLlm.new(answers.merge("Quick update" => lookalike)))

    expect(report).to include("Company: 2 of 3 right", "Stage: 2 of 3 right")
    expect(report[/## Extraction misses.*?\n## /m]).to include("gmail/g-3.eml", "Startup", "no Opportunity")
  end

  it "shows the Participants and Interviews it made for eyeballing, without scoring them" do
    _, report = run

    shown = report[/## Opportunities, not scored.*?\n## /m]
    expect(shown).to include("#1 Startup", "Engineer", "screening", "Jo Recruiter (recruiter)",
                             "technical, proposed, Sam CTO", "gmail/g-1.eml, gmail/g-2.eml, gmail/g-3.eml")
  end

  it "shows unlabelled samples without counting them, and marks Emails cut to length" do
    append_label("gmail/g-8.eml", <<~EML, label: "")
      From: Jo Recruiter <jo@startup.example>
      Subject: The long one
      Date: Thu, 5 Nov 2026 10:00:00 +0000
      Message-ID: <eight@startup.example>

      #{'All the details. ' * 1_000}
    EML

    _, report = run(ScriptedLlm.new(answers.merge("The long one" => relevant(opening(match: "__CANDIDATE__")))))

    expect(report).to include("Unlabelled, not scored: 1", "Interview Emails: 3 caught, 0 missed")
    expect(row(report, "gmail/g-8.eml")).to include("cut", "relevant: #1")
    expect(row(report, "gmail/g-1.eml")).not_to include("cut")
  end
end
