require "rails_helper"

RSpec.describe LlmKey do
  def test_result(outcome, provider: "anthropic") = LlmKeyTest::Result.new(provider:, outcome:)
  def key(provider = "anthropic") = LlmKey.new(Setting.current, provider)

  def refusal(kind, key: "sk-ant-spec", provider: "anthropic")
    LlmClient::Failed.new("refused", duration_ms: 5, provider:, kind:, key_digest: LlmClient::Failed.digest(key))
  end

  it "is the key of the model in use, saved or not, read without decrypting it" do
    expect(LlmKey.in_use).to have_attributes(provider: "anthropic", name: "Anthropic", saved?: false, works?: false)

    Setting.current.update!(anthropic_api_key: "sk-ant-secret")

    expect(LlmKey.in_use).to have_attributes(provider: "anthropic", saved?: true, works?: true)
    expect { LlmKey.new(Setting.current, "openai") }.to raise_error(KeyError)
  end

  describe "what it can be used for" do
    it "refuses extraction and lookups while no key is saved" do
      expect(LlmKey.in_use.refusal(:extraction)).to eq(:not_saved)
      expect(LlmKey.in_use.refusal(:lookup)).to eq(:not_saved)
    end

    it "allows both once a key is saved, while searching is unknown" do
      llm_setting

      expect(LlmKey.in_use).to be_allows(:extraction)
      expect(LlmKey.in_use).to be_allows(:lookup)
    end

    it "refuses both while the key is failing" do
      llm_setting
      key.failing!(:no_credits)

      expect(LlmKey.in_use.refusal(:extraction)).to eq(:failing)
      expect(LlmKey.in_use.refusal(:lookup)).to eq(:failing)
    end  end

  describe "status" do
    it "is working, and not known to search or not, once a key is saved" do
      llm_setting

      expect(LlmKey.in_use).to have_attributes(failing?: false, failure: nil, failure_headline: nil, can_search: :unknown)
    end

    it "is failing, with why and its headline, once a call fails because of the key" do
      llm_setting

      key.failing!(:no_credits)

      expect(LlmKey.in_use).to have_attributes(failing?: true, failure: :no_credits, failure_headline: "This key has no credits.")
    end

    it "only fails for a wrong key or no credits" do
      llm_setting

      expect { key.failing!(:rate_limited) }.to raise_error(ArgumentError)
    end

    it "is working again once a new key is saved, with searching unknown again" do
      llm_setting
      key.tested!(test_result(:works))
      key.failing!(:wrong_key)

      Setting.current.update!(anthropic_api_key: "sk-ant-new")

      expect(LlmKey.in_use).to have_attributes(failing?: false, can_search: :unknown)
    end

    it "keeps the status when other settings change" do
      llm_setting
      key.failing!(:wrong_key)

      Setting.current.update!(screening_quiet_days: 21)

      expect(LlmKey.in_use.failure).to eq(:wrong_key)
    end

    it "is read without decrypting the key, so banners still render if the encryption keys were lost" do
      llm_setting
      key.failing!(:wrong_key)
      Setting.connection.execute("UPDATE settings SET anthropic_api_key = 'not encrypted with these keys'")

      expect(LlmKey.in_use(Setting.current.reload)).to have_attributes(saved?: true, failing?: true, failure: :wrong_key)
    end
  end

  describe "a refused call" do
    it "marks the key that made it failing, and says it was blamed" do
      llm_setting

      expect(LlmKey.refused!(refusal(:no_credits))).to be(true)
      expect(LlmKey.in_use.failure).to eq(:no_credits)
    end
    it "doesn't blame a key saved since the call was made" do
      llm_setting(key: "sk-ant-new")

      expect(LlmKey.refused!(refusal(:wrong_key, key: "sk-ant-old"))).to be(false)
      expect(LlmKey.in_use).not_to be_failing
    end

    it "doesn't blame the key for a failure that isn't its fault" do
      llm_setting

      %i[rate_limited no_network failed].each { expect(LlmKey.refused!(refusal(_1))).to be(false) }
      expect(LlmKey.in_use).not_to be_failing
    end
  end

  describe "a test" do
    it "is working after a pass, which also says whether the key can search" do
      llm_setting
      key.failing!(:no_credits)

      key.tested!(test_result(:works))
      expect(LlmKey.in_use).to have_attributes(failing?: false, can_search: :yes)
    end

    it "counts a key that reads mail but whose search failed for another reason as working, searching still unknown" do
      llm_setting
      key.failing!(:wrong_key)

      key.tested!(test_result(:search_failed))

      expect(LlmKey.in_use).to have_attributes(failing?: false, can_search: :unknown)
    end

    it "is failing after a test that finds a wrong key or no credits" do
      llm_setting

      key.tested!(test_result(:wrong_key))
      expect(LlmKey.in_use.failure).to eq(:wrong_key)

      key.tested!(test_result(:no_credits))
      expect(LlmKey.in_use.failure).to eq(:no_credits)
    end

    it "leaves the status alone when it was rate limited, couldn't reach the provider or failed for another reason" do
      llm_setting
      key.failing!(:no_credits)

      %i[rate_limited no_network failed key_unreadable].each { key.tested!(test_result(_1)) }

      expect(LlmKey.in_use.failure).to eq(:no_credits)
    end
  end

  describe "catching up" do
    include ActiveJob::TestHelper

    def caught_up = enqueued_jobs.count { _1["job_class"] == "LlmKeyCatchUpJob" }

    it "happens once for each test the key in use passes, but not as soon as a key is saved" do
      llm_setting
      key.failing!(:no_credits)

      Setting.current.update!(anthropic_api_key: "sk-ant-topped-up")
      expect(caught_up).to eq(0)

      %i[works search_failed].each { key.tested!(test_result(_1)) }
      expect(caught_up).to eq(2)
    end

    it "doesn't happen on a test that didn't pass, or other changes" do
      setting = llm_setting

      %i[wrong_key no_credits rate_limited no_network failed key_unreadable].each { key.tested!(test_result(_1)) }
      setting.update!(screening_quiet_days: 21)

      expect(caught_up).to eq(0)
    end
  end
end
