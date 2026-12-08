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
end
