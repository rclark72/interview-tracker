# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe SampleFetcher::Header do
  it "unfolds and decodes encoded words" do
    h = described_class.parse("Subject: =?UTF-8?B?SW50ZXJ2aWV3IOKAkyBBY21l?=\r\n =?UTF-8?Q?_next_steps?=\r\nFrom: Jo <jo@acme.com>\r\n")
    expect(h["subject"]).to eq("Interview – Acme next steps")
    expect(h["from"]).to eq("Jo <jo@acme.com>")
  end

  it "extracts the sender domain" do
    expect(described_class.sender_domain("Jo <jo@Mail.Acme.com>")).to eq("mail.acme.com")
  end
end

RSpec.describe SampleFetcher::Guess do
  def kind(from, subject) = described_class.kind(from:, subject:)

  it "spots interview mail" do
    expect(kind("Jo <jo@acme.com>", "Staff Engineer role at Acme")).to eq("outreach")
    expect(kind("no-reply@us.greenhouse-mail.io", "Thank you for applying to Acme")).to eq("ats_notice")
    expect(kind("Acme <no-reply@ashbyhq.com>", "Update on your application")).to eq("ats_notice")
    expect(kind("Jo <jo@acme.com>", "Unfortunately we will not move forward")).to eq("rejection")
    expect(kind("Calendly <notifications@calendly.com>", "New event: Acme intro")).to eq("scheduling")
    expect(kind("Jo <jo@acme.com>", "Your offer from Acme")).to eq("offer")
  end

  it "spots lookalikes" do
    expect(kind("LinkedIn <jobalerts-noreply@linkedin.com>", "30+ new jobs for Staff Engineer")).to eq("job_alert")
    expect(kind("Indeed <alert@indeed.com>", "Acme is hiring")).to eq("job_alert")
  end

  it "keeps LinkedIn InMail from a recruiter as outreach" do
    expect(kind("Jo via LinkedIn <inmail-hit-reply@linkedin.com>", "Opportunity at Acme")).to eq("outreach")
  end

  it "ignores unrelated mail" do
    expect(kind("Shop <deals@shop.com>", "Your order has shipped")).to be_nil
  end

  it "labels kinds" do
    expect(described_class.label("rejection")).to eq("interview")
    expect(described_class.label("job_alert")).to eq("lookalike")
    expect(described_class.label(nil)).to eq("lookalike")
  end
end
