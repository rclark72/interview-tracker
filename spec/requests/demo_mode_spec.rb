require "rails_helper"

# Running the Demo (onboarding spec, section 8). The journey is in spec/system/demo_spec.rb; what
# leaving keeps is Demo's (spec/models/demo_spec.rb).
RSpec.describe "Demo mode", type: :request do
  include ActiveJob::TestHelper

  def page = Nokogiri::HTML(response.body)
  def banners = page.css(".banner").map { _1.text.squish }

  def start_demo = Demo.start!(time_zone: "America/Chicago")

  describe "Try it with demo data" do
    it "loads the demo in the browser's time zone and opens the tracker" do
      allow(DemoLoader).to receive(:call).and_call_original

      post demo_path, params: { time_zone: "America/Chicago" }

      expect(response).to redirect_to(root_path)
      expect(DemoLoader).to have_received(:call).with(time_zone: "America/Chicago")
      expect(Setting.current.demo_loaded).to be(true)
    end

    it "is offered from the welcome, the blocked Finish and the Finish setting up banner" do
      get welcome_path
      expect(page.at_css("form[action='#{demo_path}'] button").text).to eq("Try it with demo data")

      Setting.current.tap(&:save!).open_setup_step!("finish")
      get setup_path
      expect(page.at_css(".setup-now form[action='#{demo_path}'] button").text).to eq("Try it with demo data meanwhile")

      Setting.current.finish_setup_later!
      get root_path
      expect(page.at_css(".banner form[action='#{demo_path}'] button").text).to eq("try it with demo data")
      expect(banners.first).to end_with("Resume or try it with demo data.")
    end

    it "is offered only on an empty tracker" do
      Setting.current.finish_setup_later!
      Opportunity.start!(role_title: "Staff Engineer")

      get root_path
      expect(page.at_css("form[action='#{demo_path}']")).to be_nil

      post demo_path, params: { time_zone: "America/Chicago" }
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq("The Demo only loads on an empty tracker.")
      expect(Setting.current.demo_loaded).to be(false)
    end

    # Leaving wipes every row but Settings and an Inbox with no mail read, so nothing else the
    # owner saved may be there when it loads.
    {
      "setup has finished" => -> { Setting.create!(setup_finished_at: Time.current) },
      "a Company was saved" => -> { Company.create!(name: "Acme") }
    }.each do |what, real_data|
      it "is refused once #{what}" do
        instance_exec(&real_data)

        post demo_path, params: { time_zone: "America/Chicago" }

        expect(flash[:alert]).to eq("The Demo only loads on an empty tracker.")
        expect(Setting.current.demo_loaded).to be(false)
        expect(Opportunity.count).to eq(0)
      end
    end

    it "loads with an Inbox that has a saved password and no mail read, which leaving keeps" do
      Inbox.create!(provider: :gmail, address: "jordan.lee@gmail.com", app_password: "abcd efgh ijkl mnop")

      post demo_path, params: { time_zone: "America/Chicago" }

      expect(Setting.current.demo_loaded).to be(true)
    end
  end

  it "shows the demo banner in place of the setup banner on every page, never dismissable" do
    Setting.current.finish_setup_later!
    start_demo

    [ root_path, settings_path, filtered_emails_path, opportunity_path(Opportunity.first) ].each do |path|
      get path
      expect(banners).to include("Demo: made-up data, nothing syncs. Reset demo Set it up for real")
      expect(banners.grep(/Finish setting up|Dismiss/)).to be_empty
    end
    expect(page.at_css(".banner-demo form[action='#{reset_demo_path}']")["data-turbo-confirm"]).to be_present
    expect(page.at_css(".banner-demo form[action='#{demo_path}']")["data-turbo-confirm"]).to be_present
  end

  it "Reset demo loads it again and Set it up for real opens the checklist where the owner left" do
    Setting.current.tap(&:save!).complete_setup_step!("time_zone", "done")
    start_demo

    post reset_demo_path
    expect(response).to redirect_to(root_path)
    expect(Setting.current.demo_loaded).to be(true)

    delete demo_path
    expect(response).to redirect_to(setup_path)
    expect(Setting.current.demo_loaded).to be(false)
    expect(Opportunity.count).to eq(0)
    follow_redirect!
    expect(page.at_css(".setup-step.setup-now h2").text).to include("Your mail and what it costs")
  end

  it "keeps the setup pages for after the demo" do
    start_demo

    get setup_path
    expect(response).to redirect_to(root_path)
    get welcome_path
    expect(response).to redirect_to(root_path)
  end

  describe "Not available in demo" do
    before { start_demo }

    it "answers Test connection, Send on, Look up again and Add Inbox" do
      allow(Imap::Session).to receive(:connect)
      inbox = Inbox.sole
      filtered = Email.filtered.first
      company = Company.first

      requests = {
        "Test connection" => -> { post test_settings_inbox_path(inbox), params: { inbox: { app_password: "abcd" } } },
        "Send on" => -> { post send_on_filtered_email_path(filtered) },
        "Look up again" => -> { post company_profile_path(company) },
        "Add Inbox" => lambda {
          post settings_inboxes_path, params: { inbox: { provider: "gmail", address: "jordan.lee@gmail.com", app_password: "abcd" } }
        }
      }
      requests.each do |action, request|
        instance_exec(&request)
        expect(flash[:alert]).to eq("Not available in demo"), action
      end

      expect(Imap::Session).not_to have_received(:connect)
      expect(enqueued_jobs).to be_empty
      expect(Inbox.count).to eq(1)
      expect(CompanyProfile.count).to eq(0)
      expect(filtered.reload).to be_filtered
    end

    it "shows them as not available" do
      get settings_path
      expect(page.css("#new-inbox").text).to include("Not available in demo")
      expect(page.at_css("#new-inbox input[type=submit]")).to be_nil
      expect(page.at_css("#inbox-#{Inbox.sole.id}").text).to include("Not available in demo")
      expect(page.css("#inbox-#{Inbox.sole.id} button").map(&:text)).not_to include("Test connection")

      get filtered_emails_path
      expect(page.css("button").map(&:text)).not_to include("Check this email")
      expect(page.text).to include("Not available in demo")

      get opportunity_path(Opportunity.where.not(company: nil).first)
      expect(page.css("button").map(&:text)).not_to include("Look up again", "Check this email")
      expect(page.at_css("#company-profile").text).to include("Not available in demo")
    end

    it "saves an Apify key and runs only its free test, catching nothing up" do
      stub_apify_key_test
      ContactProfile.first.update!(status: :failed, failure_reason: "no_credits")

      expect {
        perform_enqueued_jobs { patch settings_apify_key_path, params: { setting: { apify_api_key: "apify_api_spec" } } }
      }.not_to change { [ ContactProfile.pluck(:status, :raw), LinkedinSearch.count, OwnerProfile.current.raw ] }

      expect(ApifyKey.new).to be_works
      expect(a_request(:any, %r{\Ahttps://api\.apify\.com/})).to have_been_made.twice
      expect(WebMock).to have_requested(:get, "https://api.apify.com/v2/users/me").once
      expect(WebMock).to have_requested(:get, "https://api.apify.com/v2/users/me/limits").once
    end

    it "saves an Inbox password without testing it" do
      allow(Imap::Session).to receive(:connect)

      patch settings_inbox_path(Inbox.sole), params: { inbox: { app_password: "abcd efgh ijkl mnop" } }

      expect(Imap::Session).not_to have_received(:connect)
    end
  end

  it "shows Brandfetch logos only once a client ID is saved, and initials until then" do
    start_demo

    get root_path
    expect(response.body).not_to include("brandfetch")
    expect(page.css(".mono")).to be_present

    Setting.current.update!(brandfetch_client_id: "bf-spec")
    get root_path
    expect(page.css("img").map { _1["src"] }).to include(a_string_starting_with("https://cdn.brandfetch.io/domain/meta.com?c=bf-spec"))
  end

  it "shows Contact profiles and Interviewer briefs on its Interviews, and can't look them up again or rewrite them" do
    start_demo

    meta = Opportunity.joins(:company).find_by!(companies: { name: "Meta" })
    get opportunity_path(meta)

    people = page.css(".ir-person")
    expect(people.size).to eq(meta.interviews.sum { _1.contacts.size })
    expect(people).to all(satisfy { _1.at_css("details.lp") && _1.at_css("details.ib li") })
    expect(page.css("details.ib[open]").size).to eq(1)
    expect(page.css("details.ib .ib-state, details.ib .ib-owner")).to be_empty

    Setting.current.update!(anthropic_api_key: "sk-ant-spec", apify_api_key: "apify_api_spec")
    get opportunity_path(meta)

    look_up_again = meta.interviews.flat_map(&:contacts).map { "form[action='#{contact_profile_path(_1)}'] input[name=_method][value=patch]" }
    expect(page.css(*look_up_again)).to be_empty
    expect(page.css("form[action^='/interviewer_briefs/']")).to be_empty
  end

  it "says nothing syncs on Sync now" do
    start_demo

    post sync_path

    expect(flash[:alert]).to eq("Nothing syncs in the Demo.")
    expect(SyncInboxesJob).not_to have_been_enqueued
  end

  it "hides an Inbox with no mail read, left from an unfinished setup, while the demo runs" do
    Inbox.create!(provider: :gmail, address: "jordan.lee@gmail.com", app_password: "abcd efgh ijkl mnop").failing!("Invalid")
    Setting.current.finish_setup_later!
    start_demo

    get settings_path
    expect(page.text).not_to include("jordan.lee@gmail.com")
    get root_path
    expect(page.text).not_to include("jordan.lee@gmail.com")

    delete demo_path
    get settings_path
    expect(page.text).to include("jordan.lee@gmail.com")
  end
end
