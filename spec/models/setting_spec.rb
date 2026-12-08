require "rails_helper"

RSpec.describe Setting do
  it "keeps each provider's API key encrypted and knows whether the model in use has one" do
    setting = Setting.current
    expect(setting).to have_attributes(new_record?: true, llm_model: "claude-haiku-5-5", llm_provider: "anthropic")
    expect(setting).not_to be_llm_ready

    setting.update!(openai_api_key: " sk-openai-secret \n", llm_model: "gpt-6-luna")

    expect(Setting.current.reload).to have_attributes(openai_api_key: "sk-openai-secret", llm_provider: "openai")
    expect(Setting.current).to be_llm_ready
    expect(Setting.current.llm_key).to eq("sk-openai-secret")
    expect(Setting.current.llm_key_saved?("anthropic")).to be(false)
    expect(Setting.connection.select_value("SELECT openai_api_key FROM settings")).not_to include("sk-openai")
  end

  describe "Quiet periods" do
    it "has one per Stage past Prospect, with the decided defaults" do
      setting = Setting.current

      expect(setting.quiet_period_length("applied")).to eq(30.days)
      expect(setting.quiet_period_length("screening")).to eq(14.days)
      expect(setting.quiet_period_length("interviewing")).to eq(14.days)
      expect(setting.quiet_period_length("offer")).to eq(10.days)
    end

    it "has none for Prospect or a closed Stage" do
      %w[prospect rejected withdrawn ghosted].each do |stage|
        expect(Setting.current.quiet_period_length(stage)).to be_nil
      end
    end

    it "keeps an edited period" do
      Setting.current.update!(screening_quiet_days: 21)

      expect(Setting.current.quiet_period_length(:screening)).to eq(21.days)
    end

    it "is a whole number of days, at least one" do
      expect(Setting.new(offer_quiet_days: 0)).not_to be_valid
      expect(Setting.new(offer_quiet_days: 2.5)).not_to be_valid
      expect(Setting.new(offer_quiet_days: nil)).not_to be_valid
    end
  end

  it "only offers the candidate models" do
    expect(Setting.new(llm_model: "gpt-2")).not_to be_valid
  end

  it "copies itself, unsaved, with another model in use, counting a key it can't decrypt as not saved" do
    Setting.current.update!(openai_api_key: "sk-openai-secret", anthropic_api_key: "sk-ant-secret")
    Setting.connection.execute("UPDATE settings SET anthropic_api_key = 'not encrypted with these keys'")

    copy = Setting.current.reload.with_model("gpt-6-luna")

    expect(copy).to have_attributes(new_record?: true, llm_model: "gpt-6-luna", openai_api_key: "sk-openai-secret",
                                    anthropic_api_key: nil)
    expect(Setting.current.reload.llm_model).to eq("claude-haiku-5-5")
  end

  describe "the LLM key's status" do
    def test_result(outcome, provider: "anthropic") = LlmKeyTest::Result.new(provider:, outcome:)

    it "is working, and not known to search or not, once a key is saved" do
      setting = llm_setting

      expect(setting).to have_attributes(llm_key_status: :working, llm_key_failing?: false, llm_key_failure: nil,
                                         llm_key_can_search: :unknown)
    end

    it "is failing, with why, once a call fails because of the key, and only for that provider's key" do
      setting = llm_setting
      setting.update!(openai_api_key: "sk-openai-spec")

      Setting.current.llm_key_failing!("anthropic", :no_credits)

      expect(Setting.current).to have_attributes(llm_key_status: :failing, llm_key_failing?: true, llm_key_failure: :no_credits)
      expect(Setting.current.llm_key_status("openai")).to eq(:working)
      Setting.current.update!(llm_model: "gpt-6-luna")
      expect(Setting.current).not_to be_llm_key_failing
    end

    it "is working again once a new key is saved, with searching unknown again" do
      setting = llm_setting
      setting.llm_key_tested!(test_result(:cant_search))
      setting.llm_key_failing!("anthropic", :wrong_key)

      setting.update!(anthropic_api_key: "sk-ant-new")

      expect(Setting.current).to have_attributes(llm_key_status: :working, llm_key_failure: nil, llm_key_can_search: :unknown)
    end

    it "keeps the status when the model in use or another provider's key changes" do
      llm_setting.llm_key_failing!("anthropic", :wrong_key)

      Setting.current.update!(openai_api_key: "sk-openai-spec", llm_model: "claude-haiku-5-5")

      expect(Setting.current.llm_key_failure).to eq(:wrong_key)
    end

    it "is working after a passing test, which also says whether the key can search" do
      setting = llm_setting
      setting.llm_key_failing!("anthropic", :no_credits)

      setting.llm_key_tested!(test_result(:works))
      expect(Setting.current).to have_attributes(llm_key_status: :working, llm_key_can_search: :yes)

      Setting.current.llm_key_failing!("anthropic", :no_credits)
      Setting.current.llm_key_tested!(test_result(:cant_search))
      expect(Setting.current).to have_attributes(llm_key_status: :working, llm_key_can_search: :no)
    end

    it "counts a key that reads mail but whose search failed for another reason as working, searching still unknown" do
      setting = llm_setting
      setting.llm_key_failing!("anthropic", :wrong_key)

      setting.llm_key_tested!(test_result(:search_failed))

      expect(Setting.current).to have_attributes(llm_key_status: :working, llm_key_can_search: :unknown)
    end

    it "is failing after a test that finds a wrong key or no credits" do
      llm_setting.llm_key_tested!(test_result(:wrong_key))
      expect(Setting.current).to have_attributes(llm_key_status: :failing, llm_key_failure: :wrong_key)

      Setting.current.llm_key_tested!(test_result(:no_credits))
      expect(Setting.current.llm_key_failure).to eq(:no_credits)
    end

    it "is left alone by a test that was rate limited, couldn't reach the provider or failed for another reason" do
      llm_setting.llm_key_failing!("anthropic", :no_credits)

      %i[rate_limited no_network failed key_unreadable].each { Setting.current.llm_key_tested!(test_result(_1)) }

      expect(Setting.current).to have_attributes(llm_key_status: :failing, llm_key_failure: :no_credits)
    end

    describe "passing again" do
      include ActiveJob::TestHelper

      def caught_up = enqueued_jobs.count { _1["job_class"] == "LlmKeyCatchUpJob" }

      it "catches up once for each test the key in use passes, but not as soon as a key is saved" do
        setting = llm_setting
        setting.llm_key_failing!("anthropic", :no_credits)

        setting.update!(anthropic_api_key: "sk-ant-topped-up")
        expect(caught_up).to eq(0)

        %i[works cant_search search_failed].each { Setting.current.llm_key_tested!(test_result(_1)) }
        expect(caught_up).to eq(3)
      end

      it "catches up when the model in use switches to another provider whose saved key isn't failing" do
        setting = llm_setting
        setting.update!(openai_api_key: "sk-openai-spec")
        setting.llm_key_failing!("anthropic", :no_credits)

        setting.update!(llm_model: "gpt-6-luna")
        expect(caught_up).to eq(1)

        setting.update!(llm_model: "claude-haiku-5-5")
        setting.update!(llm_model: "gemini-3.5-flash-lite")
        expect(caught_up).to eq(1)
      end

      it "leaves a key typed along with the switch to its own test" do
        llm_setting.update!(llm_model: "gpt-6-luna", openai_api_key: "sk-openai-spec")

        expect(caught_up).to eq(0)
      end

      it "doesn't catch up on a test that didn't pass, another provider's key's test, or other changes" do
        setting = llm_setting

        %i[wrong_key no_credits rate_limited no_network failed key_unreadable].each { setting.llm_key_tested!(test_result(_1)) }
        setting.update!(screening_quiet_days: 21)
        setting.llm_key_tested!(test_result(:works, provider: "openai"))

        expect(caught_up).to eq(0)
      end
    end

    it "is read without decrypting the key, so banners still render if the encryption keys were lost" do
      llm_setting.llm_key_failing!("anthropic", :wrong_key)
      Setting.connection.execute("UPDATE settings SET anthropic_api_key = 'not encrypted with these keys'")

      expect(Setting.current.reload).to have_attributes(llm_key_failing?: true, llm_key_failure: :wrong_key)
    end
  end
end
