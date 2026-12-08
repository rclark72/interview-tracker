require "rails_helper"

# The setup checklist: six steps on one page, done and skipped ones folded, the step the owner is
# on open, and moving between them (onboarding spec, section 4).
RSpec.describe "Setup checklist", type: :request do
  def page = Nokogiri::HTML(response.body)
  def step(title) = page.css(".setup-step").find { _1.at_css("h2").text == title }
  def open_step = page.at_css(".setup-step.setup-now")
  def button(node, text) = node.css("button").find { _1.text.strip == text }

  def show_checklist
    follow_redirect! while response&.redirect?
    get setup_path unless request&.path == setup_path && response.ok?
  end

  it "opens at the first step, with each later step dimmed" do
    get setup_path

    expect(page.at_css("h1").text).to eq("Set up your tracker")
    expect(page.at_css(".top").text.squish).to include("0 of 5 done", "Finish later")
    expect(open_step.at_css("h2").text).to eq("Time zone")
    expect(open_step.text).to include("Every date and time in the tracker is shown in this zone.")
    expect(page.css(".setup-step.setup-not-yet h2").map(&:text)).to eq(
      [ "Your mail and what it costs", "LLM key", "First Inbox", "Company logos", "Finish" ]
    )
    expect(button(open_step, "Continue")).to be_present
    expect(button(open_step, "Skip for now")).to be_nil
  end

  it "saves the time zone on Continue, folds the step with its summary, and comes back to the next step later" do
    post continue_setup_step_path("time_zone"), params: { setting: { time_zone: "London" } }

    expect(response).to redirect_to(setup_path)
    expect(Setting.current.time_zone).to eq("London")
    get root_path
    expect(response).to redirect_to(welcome_path)
    get setup_path
    expect(open_step.at_css("h2").text).to eq("Your mail and what it costs")
    expect(step("Time zone").text.squish).to include("London", "Change")
    expect(step("Time zone")["class"]).to include("setup-done")
    expect(page.at_css(".top").text).to include("1 of 5 done")
  end

  it "marks the mail step done with Got it" do
    Setting.current.open_setup_step!("mail")

    post continue_setup_step_path("mail")
    show_checklist

    expect(Setting.current.setup_step_state("mail")).to eq("done")
    expect(open_step.at_css("h2").text).to eq("LLM key")
  end

  it "skips the LLM key and Company logos only, folds a skipped step with Set up, and reopens it" do
    Setting.current.open_setup_step!("llm")

    post skip_setup_step_path("llm")
    show_checklist

    expect(open_step.at_css("h2").text).to eq("First Inbox")
    expect(step("LLM key").text.squish).to include("Skipped", "Set up")
    expect(button(open_step, "Skip for now")).to be_nil

    patch setup_path, params: { step: "llm" }
    show_checklist
    expect(open_step.at_css("h2").text).to eq("LLM key")

    post skip_setup_step_path("inbox")
    expect(response).to have_http_status(:not_found)
  end

  it "goes Back to the step before" do
    Setting.current.open_setup_step!("llm")
    get setup_path

    back = button(open_step, "Back").ancestors("form").first
    expect(back.at_css("input[name='step']")["value"]).to eq("mail")
    patch setup_path, params: { step: "mail" }
    show_checklist

    expect(open_step.at_css("h2").text).to eq("Your mail and what it costs")
  end

  it "lets the owner Continue past a key step with nothing saved, and says so when it folds" do
    Setting.current.open_setup_step!("llm")

    post continue_setup_step_path("llm")
    show_checklist

    expect(Setting.current.setup_step_state("llm")).to eq("done")
    expect(open_step.at_css("h2").text).to eq("First Inbox")
    expect(step("LLM key").text.squish).to include("No key saved")
  end

  it "goes Back from the first step to the welcome" do
    get setup_path

    expect(open_step.css("a").find { _1.text == "Back" }["href"]).to eq(welcome_path)
  end

  it "calls the First Inbox an Inbox, never a mailbox" do
    Setting.current.open_setup_step!("inbox")
    get setup_path

    expect(open_step.at_css("p.mute").text).to eq("The Inbox your job search happens in. It's read with an app password, never your real password.")
  end

  it "keeps the banners, such as an Inbox refusing its login" do
    Inbox.create!(provider: :gmail, address: "owner@gmail.com", app_password: "abcd").failing!("Invalid credentials")

    get setup_path

    expect(page.at_css(".banner-alert").text).to include("owner@gmail.com (Gmail) refused the login")
  end

  it "leaves by Finish later for the tracker, which no longer sends the owner back to the welcome" do
    get setup_path

    post page.css(".top form").find { _1.text.strip == "Finish later" }["action"]
    expect(response).to redirect_to(root_path)
    get root_path
    expect(response).to have_http_status(:ok)
  end

  it "says what happens to the owner's mail and what reading it cost on a real inbox" do
    Setting.current.open_setup_step!("mail")
    get setup_path

    text = open_step.text.squish
    expect(text).to include(
      "Your mail is only read.", "A filter on this computer sets aside about 4 in 10 emails",
      "The rest go to the LLM you pick next", "That provider sees those emails.",
      "Logos, if you add them, load from Brandfetch, which sees which Companies you open."
    )
    table = open_step.at_css("table")
    expect(table.at_css("caption").text).to eq("What reading two months of mail cost on a real inbox of 2,500 emails")
    expect(table.css("tr").map { _1.css("th, td").map { |cell| cell.text.squish } }).to eq([
      [ "Claude Haiku 5.5 or GPT-6 Luna", "about $1.60" ],
      [ "Gemini Flash-Lite", "about $3" ],
      [ "After that", "about 40¢ per 1,000 new emails, plus about 2¢ per new Company" ]
    ])
    expect(button(open_step, "Got it")).to be_present
  end
end
