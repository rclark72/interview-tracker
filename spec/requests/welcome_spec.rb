require "rails_helper"

# The welcome before setup starts, word for word from #113 (onboarding spec, section 4).
RSpec.describe "Welcome", type: :request do
  it "says what the tracker does and needs, previews the six steps, and offers both ways in" do
    get welcome_path

    page = Nokogiri::HTML(response.body)
    text = page.text.squish
    expect(page.at_css("h1").text).to eq("Set up your tracker")
    expect(text).to include(
      "This tracker reads your job-search mail and keeps every Opportunity, Interview and Follow-up on one board, " \
      "on this computer. Setting it up takes about 10 minutes.",
      "You'll need an app password for your mail and an LLM key with about $5 of prepaid credit.",
      "A made-up job search at real companies. Nothing reads your mail."
    )
    expect(page.css(".setup-step h2").map(&:text)).to eq(
      [ "Time zone", "Your mail and what it costs", "LLM key", "First Inbox", "Company logos", "Finish" ]
    )
    expect(page.css(".setup-step.setup-not-yet").size).to eq(6)
    expect(page.css("a.btn.pri").find { _1.text == "Set it up for real" }["href"]).to eq(setup_path)
    expect(page.css("button").map(&:text)).to include("Try it with demo data")
  end
end
