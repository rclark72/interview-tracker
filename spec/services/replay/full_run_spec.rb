require "rails_helper"

RSpec.describe Replay::FullRun do
  # Answers like the LLM's, picked by the Email's subject, "sent: " and the subject for the sent-mail
  # call, with __CANDIDATE__ standing for the first candidate Opportunity it is given and
  # __DEADLINE__ for the first open Deadline. Keeps the subject of every call it is asked.
  class ScriptedLlm
    attr_reader :calls, :model

    def initialize(answers, model: "claude-haiku-5-5")
      @answers = answers
      @model = model
      @calls = []
    end

    def provider = Setting::LLM_MODELS.dig(model, :provider) || "anthropic"

    def call(instructions:, input:, schema:)
      subject = input[/^Subject: (.*)$/, 1]
      subject = "sent: #{subject}" if input.start_with?("Email the owner sent:")
      @calls << subject
      answer = @answers.fetch(subject) { raise "no scripted answer for #{subject.inspect}" }
      raise answer if answer.is_a?(LlmClient::Failed)

      answer = JSON.parse(answer.to_json.gsub("__CANDIDATE__", input[/^- id (\d+):/, 1].to_s)
                                        .gsub("__DEADLINE__", input[/^\s*- id (\d+): .*, due /, 1].to_s))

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
      "role" => { "title" => role.to_s, "level" => "", "location" => "", "remote" => "", "employment_type" => nil,
                  "compensation" => "", "posting_link" => "", "other_details" => "" },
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
          "duration_minutes" => nil, "reschedule_needed" => false, "people" => [ "Sam CTO" ], "confidence" => "medium" }
      ])),
      "Quick update" => relevant(opening(match: "__CANDIDATE__")),
      "Ten tips for your next interview" => lookalike
    }
  end

  # Each run starts from an empty database, as the command's throwaway one is.
  def run(llm = ScriptedLlm.new(answers), **options)
    out = StringIO.new
    status = nil
    ApplicationRecord.transaction(requires_new: true) do
      status = described_class.new(Replay::Samples.new(@dir, owner_addresses: [ "owner@home.example" ]), llm:,
                                   out:, **options).run
      raise ActiveRecord::Rollback
    end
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

  it "counts and lists LLM errors apart from missed interview Emails" do
    _, report = run(ScriptedLlm.new(answers.merge("Quick update" => LlmClient::Failed.new("Timeout", duration_ms: 120_000))))

    expect(report).to include("Interview Emails: 2 caught, 0 missed", "LLM errors, not classified: 1")
    expect(report[/## Missed interview Emails.*?\n## /m]).not_to include("gmail/g-3.eml")
    expect(report[/## LLM errors.*?\n## /m]).to include("gmail/g-3.eml", "Timeout")
    expect(report.index("## Passed Lookalikes")).to be < report.index("## LLM errors")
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

  it "compares Stage exactly, as labelled" do
    labels = File.join(@dir, "labels.csv")
    File.write(labels, File.read(labels).sub("Startup,Engineer,screening,t1,First contact", "Startup,Engineer,Screening,t1,First contact"))

    _, report = run

    expect(report).to include("Stage: 2 of 3 right")
    expect(report[/## Extraction misses.*?\n## /m]).to include("gmail/g-1.eml", "Screening")
  end

  it "checks every message of a labelled thread the LLM classified, not only the interview ones" do
    append_label("gmail/g-8.eml", <<~EML, label: "lookalike", thread: "t1")
      From: Jo Recruiter <jo@startup.example>
      Subject: Our newsletter
      Date: Thu, 5 Nov 2026 10:00:00 +0000
      Message-ID: <eight@startup.example>

      News from Startup.
    EML

    _, report = run(ScriptedLlm.new(answers.merge("Our newsletter" => lookalike)))

    expect(report).to include("Threads on one Opportunity: 1 of 2")
    expect(report[/## Threads split.*?\n## /m]).to include("t1", "gmail/g-8.eml nowhere")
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

  # g-1 asks for a take-home, which the owner's reply g-7 sends. A Lookalike six weeks later lets
  # the Quiet period run out in between.
  it "runs the sent-mail call, the Follow-up rules and the Quiet period as of each sample's date" do
    append_label("gmail/g-9.eml", <<~EML, label: "lookalike")
      From: Digest <digest@news.example>
      Subject: December gardening
      Date: Mon, 14 Dec 2026 09:00:00 +0000
      Message-ID: <nine@news.example>

      Bulbs.
    EML
    take_home = { "kind" => "deadline", "what" => "Send the take-home", "due_on" => "2026-11-06",
                  "supporting_sentence" => "Send it by Friday.", "confidence" => "high" }
    first = answers["Interview at Startup"]
    first["opportunities"].first["follow_ups"] = [ take_home ]
    llm = ScriptedLlm.new(answers.merge("Interview at Startup" => first, "sent: Re: Interview at Startup" => {
      "completed_follow_ups" => [ { "id" => "__DEADLINE__", "supporting_sentence" => "Attached.", "confidence" => "high" } ]
    }))

    _, report = run(llm)

    expect(llm.calls).to include("sent: Re: Interview at Startup")
    expect(report).to include("LLM calls: 5 new, 0 reused, 0 failed, 1 of them on sent mail")
    shown = report[/## Opportunities, not scored.*?\n## /m]
    expect(shown).to include("Deadline due 2026-11-06, done, deadline done",
                             "screening 2026-11-02 (email); ghosted 2026-11-18 (quiet period)")
    expect(row(report, "gmail/g-1.eml")).to include("relevant: #1 Startup, Engineer, screening")
  end

  it "saves the sent-mail answer keyed on the whole input it was given, and reuses it" do
    first = answers["Interview at Startup"]
    first["opportunities"].first["follow_ups"] = [
      { "kind" => "deadline", "what" => "Send the take-home", "due_on" => "2026-11-06", "supporting_sentence" => "Send it.",
        "confidence" => "high" }
    ]
    run(ScriptedLlm.new(answers.merge("Interview at Startup" => first,
                                      "sent: Re: Interview at Startup" => { "completed_follow_ups" => [] })))

    saved = Replay::Runs.new(@dir).latest.emails.find { _1.file == "gmail/g-7.eml" }
    expect(saved.answer).to be_nil
    expect(saved.sent_mail_answers.sole.sent_mail_input_sha256).to be_present

    again = ScriptedLlm.new({})
    _, report = run(again)
    expect(again.calls).to be_empty
    expect(report).to include("LLM calls: 0 new, 5 reused, 0 failed, 1 of them on sent mail")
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

  describe "synthetic Emails" do
    # Two made-up Emails in a folder of their own: an offer from Brightwater, then a job alert.
    def synthetic_samples
      dir = File.join(@dir, "synthetic")
      FileUtils.mkdir_p(dir)
      File.binwrite(File.join(dir, "offer.eml"), <<~EML.gsub("\n", "\r\n"))
        From: Rita Hiring <rita@brightwater.example>
        To: Alex Candidate <alex@candidate.example>
        Subject: Your offer from Brightwater
        Date: Mon, 2 Nov 2026 08:00:00 +0000
        Message-ID: <offer@brightwater.example>

        We are pleased to offer you the position.
      EML
      File.binwrite(File.join(dir, "alert.eml"), <<~EML.gsub("\n", "\r\n"))
        From: Job Board <alerts@jobboard.example>
        To: Alex Candidate <alex@candidate.example>
        Subject: New roles for you
        Date: Mon, 2 Nov 2026 07:00:00 +0000
        Message-ID: <alert@jobboard.example>

        Ten new roles match your search.
      EML
      File.write(File.join(dir, "labels.csv"), <<~CSV)
        file,inbox,label,kind,company,role,stage,thread,note
        offer.eml,gmail,interview,offer,Brightwater,Engineer,offer,,
        alert.eml,gmail,lookalike,job_alert,,,,,
      CSV
      Replay::SyntheticSamples.new(dir)
    end

    def synthetic_answers
      answers.merge("Your offer from Brightwater" => relevant(opening(company: "Brightwater", stage: "offer")),
                    "New roles for you" => lookalike("A job alert."))
    end

    def synthetic_part(report) = report[/^# Synthetic Emails.*/m]

    # Both sets number their Opportunities from #1, as their reused answers assume.
    it "replays them in their own empty database and scores them in a separate section" do
      _, report = run(ScriptedLlm.new(synthetic_answers), synthetic: synthetic_samples)
      puts report if ENV["SHOW"]

      real = report[/\A.*?(?=^# Synthetic Emails)/m]
      expect(real).to include("Interview Emails: 3 caught, 0 missed", "Lookalikes: 3 stopped, 0 passed",
                              "Company: 3 of 3 right", "#1 Startup")
      expect(real).not_to include("Brightwater", "synthetic/")

      synthetic = synthetic_part(report)
      expect(synthetic).to include("made-up", "Interview Emails: 1 caught, 0 missed", "Lookalikes: 1 stopped, 0 passed",
                                   "Company: 1 of 1 right", "Stage: 1 of 1 right", "LLM calls: 2 new, 0 reused, 0 failed",
                                   "#1 Brightwater", "synthetic/offer.eml", "synthetic/alert.eml")
      expect(synthetic).not_to include("Startup", "gmail/g-1.eml", "the run took")
      expect(synthetic).to include("- Tokens: 2000 in, 400 out, 0.1 s answering\n")
    end

    it "marks their results synthetic in the saved run" do
      run(ScriptedLlm.new(synthetic_answers), synthetic: synthetic_samples)

      emails = saved_runs.sole["emails"]
      expect(emails.find { _1["file"] == "synthetic/offer.eml" }).to include("synthetic" => true, "label" => "interview")
      expect(emails.find { _1["file"] == "gmail/g-1.eml" }).to include("synthetic" => false)
    end

    it "reuses their saved answers like any other" do
      run(ScriptedLlm.new(synthetic_answers), synthetic: synthetic_samples)
      llm = ScriptedLlm.new(synthetic_answers)

      _, report = run(llm, synthetic: synthetic_samples)

      expect(llm.calls).to be_empty
      expect(synthetic_part(report)).to include("LLM calls: 0 new, 2 reused, 0 failed", "Interview Emails: 1 caught, 0 missed")
    end

    it "marks synthetic Emails as such among the changes since the last run" do
      run(ScriptedLlm.new(synthetic_answers), synthetic: synthetic_samples)
      llm = ScriptedLlm.new(synthetic_answers.merge("Quick update" => lookalike, "Your offer from Brightwater" => lookalike))

      _, report = run(llm, synthetic: synthetic_samples, fresh: true)

      rows = report[/## Changes since.*?
## /m].lines.grep(/^\| /)
      expect(rows.first).to match(/\| File \| Synthetic \| Before \| Now \|/)
      expect(rows.find { _1.include?("synthetic/offer.eml") }).to match(/\| synthetic\/offer\.eml \| synthetic \|/)
      expect(rows.find { _1.include?("gmail/g-3.eml") }).to match(/\| gmail\/g-3\.eml \|  \|/)
    end
  end

  def saved_runs
    Dir[File.join(@dir, "replay-runs/*.json")].map { JSON.parse(File.read(_1)) }.sort_by { _1["started_at"] }
  end

  describe "saved runs" do
    it "saves each run in the samples folder with the model, prompt version, raw answers, tokens and time" do
      _, report = run

      saved = saved_runs.sole
      expect(saved).to include("model" => "claude-haiku-5-5", "provider" => "anthropic",
                               "prompt_version" => Extraction::Prompt::VERSION, "preparer_version" => EmailPreparer::VERSION)
      expect(saved["duration_ms"]).to be >= 0
      first = saved["emails"].find { _1["file"] == "gmail/g-1.eml" }
      expect(first).to include("label" => "interview", "result" => "relevant: #1 Startup, Engineer, screening")
      expect(first["answer"]).to include("model" => "claude-haiku-5-5", "prompt_version" => Extraction::Prompt::VERSION,
                                         "input_tokens" => 1_000, "output_tokens" => 200, "duration_ms" => 50,
                                         "reused" => false, "error" => nil)
      expect(JSON.parse(first["answer"]["raw_answer"])).to include("relevant" => true)
      expect(saved["emails"].find { _1["file"] == "gmail/g-4.eml" }).to include("result" => "filtered (noise_list)", "answer" => nil)
      expect(File.read(File.join(@dir, "replay-runs/#{saved['id']}.md"))).to eq(report)
    end

    it "reuses a saved answer when the model, prompt version and prepared text are unchanged" do
      run
      llm = ScriptedLlm.new(answers)

      _, report = run(llm)

      expect(llm.calls).to be_empty
      expect(report).to include("Reused answers name Opportunities by the ids of the run that saved them")
      expect(report).to include("LLM calls: 0 new, 4 reused, 0 failed", "Interview Emails: 3 caught, 0 missed")
      expect(row(report, "gmail/g-2.eml")).to include("relevant: #1 Startup, Engineer, screening")
      expect(saved_runs.last["emails"].find { _1["file"] == "gmail/g-1.eml" }["answer"]).to include("reused" => true, "input_tokens" => 1_000)
    end

    it "calls again for an Email whose prepared text changed, and for one whose call failed" do
      run(ScriptedLlm.new(answers.merge("Quick update" => LlmClient::Failed.new("Timeout", duration_ms: 120_000))))
      path = File.join(@dir, "gmail/g-6.eml")
      File.binwrite(path, File.binread(path).sub("sleep.", "sleep well."))
      llm = ScriptedLlm.new(answers)

      _, report = run(llm)

      expect(llm.calls).to contain_exactly("Quick update", "Ten tips for your next interview")
      expect(report).to include("LLM calls: 2 new, 2 reused, 0 failed")
    end

    it "calls again for another model, and for every Email when fresh" do
      run
      other = ScriptedLlm.new(answers, model: "gpt-6-luna")
      run(other)
      fresh = ScriptedLlm.new(answers)
      run(fresh, fresh: true)

      expect(other.calls.size).to eq(4)
      expect(fresh.calls.size).to eq(4)
    end
  end

  it "shows tokens, time and cost from the app's price table, counting reused answers apart" do
    _, first = run
    _, second = run

    # Claude Haiku 5.5: $0.10 in and $0.50 out per million tokens; 4 answers of 1,000 in and 200 out.
    expect(first).to match(/^- Tokens: 4000 in, 800 out, 0\.2 s answering; the run took \d+\.\d s$/)
    expect(first).to include("Cost: $0.0008 for 4 answers, $0.0008 of it new")
    expect(first).to match(/^Run \S+: 7 samples from .*, in date order\.$/)
    expect(second).to include("Cost: $0.0008 for 4 answers, $0.0000 of it new")
  end

  it "says so when the model has no price" do
    _, report = run(ScriptedLlm.new(answers, model: "made-up-model"))

    expect(report).to include("Cost: unknown, made-up-model is not in the price table")
  end

  it "refuses a database that already holds Emails" do
    Email.create!(email_attributes)

    expect { run }.to raise_error(Replay::Error, /empty database/)
  end

  # Reused answers name Opportunities by id, as numbered from an empty database. SQLite gives the
  # owner's samples ids from 1 again once the synthetic Emails are rolled back; a database that
  # doesn't is refused rather than letting reused answers match the wrong Opportunity.
  it "refuses a database whose Opportunity ids don't start at 1" do
    Opportunity.create!(stage: "applied").destroy!

    expect { run }.to raise_error(Replay::Error, /Opportunity ids/)
  end

  describe "changes since an earlier run" do
    def changes(report) = report[/## Changes since.*?\n## /m]

    it "lists, at the top, the Emails whose result changed since the previous run" do
      _, first = run
      _, second = run(ScriptedLlm.new(answers.merge("Quick update" => lookalike)), fresh: true)

      expect(first).to include("No earlier run to compare with.")
      expect(second.index("## Changes since")).to be < second.index("- Interview Emails")
      expect(changes(second)).to include(saved_runs.first["id"], "gmail/g-3.eml", "relevant: #1 Startup, Engineer, screening", "lookalike")
      expect(changes(second)).not_to include("gmail/g-1.eml")
    end

    it "compares with a named run instead" do
      run
      named = saved_runs.first["id"]
      run(ScriptedLlm.new(answers.merge("Quick update" => lookalike)), fresh: true)

      _, report = run(since: named, fresh: true)

      expect(changes(report)).to include(named, "None.")
    end

    it "says when a named run does not exist" do
      expect { run(since: "nope") }.to raise_error(Replay::Error, /No saved run named nope/)
    end
  end
end
