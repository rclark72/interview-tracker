require "rails_helper"

# KeyStatus through both its adapters: a call made with the key (use) is held back while the key
# can't be used for its purpose and when the call is refused because of the key, and anything else
# is raised for the caller to retry.
RSpec.describe KeyStatus do
  include ActiveJob::TestHelper

  def holds = @holds ||= []
  def hold_back = ->(refusal, key) { holds << [ refusal, key.failure ] }

  describe "the Apify key" do
    def key = ApifyKey.new

    def look_up = key.use(:look_up, hold_back:) { ApifyClient.new.run(ApifyClient::PROFILE_ACTOR, {}) }

    it "makes no call, and holds nothing back, while no key is saved" do
      expect(look_up).to be_nil
      expect(holds).to eq([ [ :not_saved, nil ] ])
    end

    it "makes the call while the key works" do
      apify_setting
      stub_apify_profile(apify_record("a-full-profile"))

      expect(look_up).to be_present
      expect(holds).to be_empty
    end

    it "holds back with no call while the key is failing, and after a call refused because of the key" do
      apify_setting.update!(apify_key_failure: "wrong_key")
      look_up

      Setting.current.update!(apify_key_failure: nil)
      stub_apify_failure(:no_credits)
      look_up

      expect(holds).to eq([ [ :failing, :wrong_key ], [ :failing, :no_credits ] ])
      expect(key.failure).to eq(:no_credits)
    end

    it "raises any other failure for the caller to retry" do
      apify_setting
      stub_apify_failure(:rate_limited)

      expect { look_up }.to raise_error(ApifyClient::Failed) { expect(_1.kind).to eq(:couldnt_reach_linkedin) }
      expect(holds).to be_empty
    end
  end

  describe "the LLM key" do
    def key = LlmKey.in_use

    def refused(kind, key_digest: LlmClient::Failed.digest("sk-ant-spec"))
      LlmClient::Failed.new("refused", duration_ms: 1, provider: "anthropic", kind:, key_digest:)
                       .tap { _1.blamed = LlmKey.refused!(_1) }
    end

    it "holds a lookup back while the key can't search, and blames the key for a search refused for billing" do
      llm_setting
      key.use(:lookup, hold_back:) { raise refused(:cant_search) }
      key.use(:lookup, hold_back:) { raise "never called" }

      expect(holds).to eq([ [ :cant_search, nil ], [ :cant_search, nil ] ])
      expect(key.allows?(:extraction)).to be(true)
    end

    it "blames only the key that made a refused call, and raises a refusal of a key replaced since" do
      llm_setting

      expect { key.use(:extraction, hold_back:) { raise refused(:wrong_key, key_digest: "an older key") } }
        .to raise_error(LlmClient::Failed)
      expect(key.works?).to be(true)

      key.use(:extraction, hold_back:) { raise refused(:no_credits) }
      expect(holds).to eq([ [ :failing, :no_credits ] ])
    end
  end

  it "uses one name for a key with no credit left" do
    expect(ApifyKey::KEY_FAILURES).to eq(LlmKey::KEY_FAILURES)
  end
end
