require "rails_helper"

# Running and leaving the Demo (onboarding spec, section 8). What the demo holds is DemoLoader's
# (spec/services/demo_loader_spec.rb).
RSpec.describe Demo do
  include ActiveSupport::Testing::TimeHelpers

  describe ".start!" do
    it "loads the demo on an empty tracker and marks Settings as demo" do
      expect(Demo.start!(time_zone: "America/Chicago")).to be(true)

      expect(Opportunity).to exist
      expect(Setting.current).to have_attributes(demo_loaded: true, time_zone: "Central Time (US & Canada)")
    end

    it "puts aside the owner's time zone for the browser's, named as Rails names it" do
      Setting.create!(time_zone: "Berlin")

      travel_to(Time.utc(2027, 3, 10, 17, 30)) { Demo.start!(time_zone: "America/Boise", loader: ->(**) { }) }

      expect(Setting.current).to have_attributes(time_zone: "Mountain Time (US & Canada)", time_zone_before_demo: "Berlin")
    end

    it "is offered only on an empty tracker" do
      Opportunity.start!(role_title: "Staff Engineer")

      expect(Demo.start!(time_zone: "America/Chicago")).to be(false)

      expect(Opportunity.count).to eq(1)
      expect(Setting.current.demo_loaded).to be(false)
    end
  end

  describe "what runs while it does" do
    it "stops reading mail, extraction, Send on, Test connection, Add Inbox and Look up again" do
      expect(Demo::NOT_AVAILABLE).to all(satisfy { Demo.allows?(_1) })

      start_demo

      expect(Demo).to be_running
      expect(Demo::NOT_AVAILABLE.select { Demo.allows?(_1) }).to be_empty
      expect(Setting.current).not_to be_reads_mail
      expect(EmailProcessing.runs?).to be(false)
    end

    it "names only what it stops, so Company profile lookups and key tests keep running" do
      expect { Demo.allows?(:company_profile_lookup) }.to raise_error(ArgumentError)
    end
  end

  describe ".reset!" do
    it "wipes the demo and loads it again with fresh dates" do
      travel_to(Time.utc(2027, 3, 10, 17, 30)) { Demo.start!(time_zone: "America/Chicago") }
      opportunities = Opportunity.count
      Opportunity.first.destroy!

      travel_to(Time.utc(2027, 4, 20, 17, 30)) { Demo.reset!(time_zone: "America/Chicago") }

      expect(Opportunity.count).to eq(opportunities)
      expect(Inbox.count).to eq(1)
      expect(Email.maximum(:sent_at)).to be > Time.utc(2027, 4, 1)
      expect(Setting.current).to have_attributes(demo_loaded: true, time_zone: "Central Time (US & Canada)")
    end
  end

  describe ".leave!" do
    it "wipes all demo data and leaves demo mode at the step the owner left" do
      Setting.current.tap(&:save!).complete_setup_step!("time_zone", "done")
      Demo.start!(time_zone: "America/Chicago")

      Demo.leave!

      expect(Setting.tracker_empty?).to be(true)
      expect([ Opportunity, Company, Agency, Contact, Email, Inbox, Flag, FollowUp ].map(&:count)).to all(eq(0))
      expect(Setting.current).to have_attributes(demo_loaded: false, open_setup_step: "mail", first_run?: true)
    end

    it "gives back the time zone the owner chose before the demo, which it was dated in" do
      Setting.create!(time_zone: "Berlin").complete_setup_step!("time_zone", "done")
      Demo.start!(time_zone: "America/Chicago")
      Demo.reset!(time_zone: "America/Los_Angeles")

      Demo.leave!

      expect(Setting.current.time_zone).to eq("Berlin")
      expect(Setting.current.setup_step_state("time_zone")).to eq("done")
    end
  end

  # Both ways out keep what the owner saved for real and reset the rest of Settings.
  { "Reset demo" => -> { Demo.reset!(time_zone: "America/Chicago") }, "Set it up for real" => -> { Demo.leave! } }
    .each do |action, leave|
      it "#{action} keeps the LLM keys, the Brandfetch client ID, the Apify key and an Inbox with no mail read" do
        Setting.create!(llm_model: "gpt-6-luna", openai_api_key: "sk-openai-real", anthropic_api_key: "sk-ant-real",
                        brandfetch_client_id: "bf-real", apify_api_key: "apify_api_real", applied_quiet_days: 45)
          .update!(apify_key_failure: "no_credits")
        unread = Inbox.create!(provider: :gmail, address: "jordan.lee@gmail.com", app_password: "abcd efgh ijkl mnop")
        Demo.start!(time_zone: "America/Los_Angeles")

        instance_exec(&leave)

        setting = Setting.current
        expect(setting).to have_attributes(llm_model: "gpt-6-luna", openai_api_key: "sk-openai-real",
                                           anthropic_api_key: "sk-ant-real", brandfetch_client_id: "bf-real",
                                           apify_api_key: "apify_api_real", apify_key_failure: "no_credits",
                                           applied_quiet_days: 30)
        expect(Inbox.find(unread.id)).to have_attributes(address: "jordan.lee@gmail.com", password_saved?: true)
      end
    end
end
