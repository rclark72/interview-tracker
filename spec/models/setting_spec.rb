require "rails_helper"

RSpec.describe Setting do
  it "keeps the LLM API key encrypted" do
    setting = Setting.current
    expect(setting).to have_attributes(new_record?: true, llm_model: "claude-haiku-5-5", llm_provider: "anthropic")

    setting.update!(anthropic_api_key: " sk-ant-secret \n")

    expect(Setting.current.reload).to have_attributes(anthropic_api_key: "sk-ant-secret")
    expect(Setting.current.llm_key).to eq("sk-ant-secret")
    expect(Setting.connection.select_value("SELECT anthropic_api_key FROM settings")).not_to include("sk-ant")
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
    Setting.current.update!(anthropic_api_key: "sk-ant-secret")

    expect(Setting.current.reload.with_model("claude-haiku-5-5"))
      .to have_attributes(new_record?: true, llm_model: "claude-haiku-5-5", anthropic_api_key: "sk-ant-secret")

    Setting.connection.execute("UPDATE settings SET anthropic_api_key = 'not encrypted with these keys'")
    expect(Setting.current.reload.with_model("claude-haiku-5-5").anthropic_api_key).to be_nil
  end
end
