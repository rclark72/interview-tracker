require "rails_helper"

RSpec.describe ApifyKey do
  include ActiveJob::TestHelper

  def key(setting = Setting.current) = described_class.new(setting)

  it "is saved once a key is, so the rest of Contact profiles can show" do
    expect(described_class.saved?).to be(false)

    apify_setting

    expect(described_class.saved?).to be(true)
    expect(Setting.current.apify_api_key).to eq(ApifySpecHelpers::KEY)
  end

  it "keeps the key encrypted" do
    apify_setting

    stored = Setting.connection.select_value("SELECT apify_api_key FROM settings")
    expect(stored).not_to include(ApifySpecHelpers::KEY)
  end

  describe "#test!" do
    it "marks the key failing when its test finds a wrong key or no credit" do
      setting = apify_setting
      stub_apify_key_test_refused

      expect(key(setting).test!).to have_attributes(outcome: :wrong_key)
      expect(key(setting.reload)).to have_attributes(failing?: true, failure: :wrong_key, works?: false)

      stub_apify_key_test(limit: 5, spent: 5)
      key(setting).test!

      expect(key(setting.reload).failure).to eq(:no_credits)
    end

    it "works again once a test passes, and catches up each time one does" do
      setting = apify_setting
      setting.update!(apify_key_failure: "wrong_key")
      stub_apify_key_test

      expect(key(setting).test!).to have_attributes(outcome: :credit_left)
      expect(key(setting.reload)).to have_attributes(failing?: false, works?: true)
      key(setting).test!
      expect(ApifyKeyCatchUpJob).to have_been_enqueued.twice
    end

    it "catches up on nothing when a test fails or can't reach Apify" do
      setting = apify_setting
      stub_apify_key_test_refused
      key(setting).test!
      stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_timeout
      key(setting).test!

      expect(ApifyKeyCatchUpJob).not_to have_been_enqueued
    end

    it "leaves the key as it was when Apify can't be reached" do
      setting = apify_setting
      setting.update!(apify_key_failure: "no_credits")
      stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_timeout

      expect(key(setting).test!).to have_attributes(outcome: :no_network)
      expect(key(setting.reload).failure).to eq(:no_credits)
    end
  end

  it "works again when a new key is saved" do
    setting = apify_setting
    setting.update!(apify_key_failure: "wrong_key")

    setting.update!(apify_api_key: "apify_api_new")

    expect(key(setting.reload)).not_to be_failing
  end
end
