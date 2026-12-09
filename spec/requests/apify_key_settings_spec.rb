require "rails_helper"

# The Apify key in Settings (docs/contact-profiles-spec.md section 3): saved encrypted, tested at
# once with Apify's free calls, and shown working or failing beside the field. This spec checks the
# exact copy and links of each test outcome.
RSpec.describe "Apify key in Settings", type: :request do
  def page = Nokogiri::HTML(response.body)
  def form = page.at_css("#apify")
  def shown = form.at_css(".key-test")

  def save_key(key = ApifySpecHelpers::KEY)
    patch settings_apify_key_path, params: { setting: { apify_api_key: key } }
    follow_redirect!
  end

  def expect_outcome(text, link: nil, saved_anyway: true)
    expect(shown.at_css("b").text).to eq(text)
    expect(shown.at_css("a")&.then { [ _1.text, _1["href"] ] }).to eq(link)
    expect(shown.text.squish.end_with?("Saved anyway, so you can Test again without pasting it.")).to be(saved_anyway)
    expect(form.at_css("button")&.text).to eq("Test again")
  end

  it "says under the field what the key is for, and that its use is up to the owner" do
    get settings_path

    expect(form.text.squish).to include(
      "Looks up the public LinkedIn profiles of people you interview with, through your Apify account. " \
      "How you use it is up to you."
    )
    expect(form.parent.at_css("a[href='https://console.apify.com/settings/integrations']").text).to eq("Apify console")
    expect(form.at_css("button")).to be_nil
  end

  it "saves a key that works, with the credit left this month" do
    stub_apify_key_test(limit: 5, spent: 1.25)

    save_key(" #{ApifySpecHelpers::KEY} ")

    expect(Setting.current.apify_api_key).to eq(ApifySpecHelpers::KEY)
    expect(shown["class"]).to include("key-test-ok")
    expect_outcome("Works. $3.75 of $5.00 left this month.", saved_anyway: false)
    expect(form.at_css(".status").text).to eq("Working")
  end

  it "saves a wrong key anyway, marks it failing, and links to the console's API keys" do
    stub_apify_key_test_refused

    save_key

    expect(ApifyKey.new(Setting.current)).to have_attributes(saved?: true, failure: :wrong_key)
    expect_outcome("Apify doesn't recognise this key. Copy it again from the Apify console.",
                   link: [ "Open API keys", "https://console.apify.com/settings/integrations" ])
    expect(form.at_css(".status").text).to eq("Failing")
  end

  it "saves a key with no credit left this month anyway, and links to the console's billing" do
    stub_apify_key_test(limit: 5, spent: 5)

    save_key

    expect(ApifyKey.new(Setting.current).failure).to eq(:no_credits)
    expect_outcome("No credit left this month: $5.00 of $5.00 spent.",
                   link: [ "Open Billing", "https://console.apify.com/billing" ])
  end

  it "saves a key anyway when Apify can't be reached, and Test again works it once Apify answers" do
    stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_timeout

    save_key

    expect(Setting.current.apify_api_key).to eq(ApifySpecHelpers::KEY)
    expect_outcome("Couldn't reach Apify. Check this computer is online, then Test again.")

    Setting.current.update!(apify_key_failure: "no_credits")
    stub_apify_key_test(limit: 5, spent: 0)
    post test_settings_apify_key_path
    follow_redirect!

    expect(ApifyKey.new(Setting.current)).to be_works
    expect_outcome("Works. $5.00 of $5.00 left this month.", saved_anyway: false)
  end

  it "saves a key anyway when Apify answers with an error, with what it said" do
    stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_return(**ApifySpecHelpers::APIFY_ERRORS.fetch(:rate_limited))

    save_key

    expect(ApifyKey.new(Setting.current)).to have_attributes(saved?: true, failing?: false)
    expect_outcome("Apify answered with an error, so the key wasn't tested. Test again later.")
    expect(shown.at_css(".server-said").text)
      .to eq("The server said: HTTP 429 rate-limit-exceeded: You have exceeded the rate limit of 60 requests per second")
  end

  it "keeps the saved key on a blank save, without testing it" do
    apify_setting

    save_key("")

    expect(Setting.current.apify_api_key).to eq(ApifySpecHelpers::KEY)
    expect(shown).to be_nil
    expect(form.at_css("button").text).to eq("Test again")
  end

  it "removes the key" do
    apify_setting.update!(apify_key_failure: "wrong_key")

    delete settings_apify_key_path
    follow_redirect!

    expect(ApifyKey.saved?).to be(false)
    expect(Setting.current.apify_key_failure).to be_nil
    expect(form.at_css("button")).to be_nil
  end

  it "asks for a key before Test again" do
    post test_settings_apify_key_path

    expect(response).to redirect_to(settings_path)
    expect(flash[:alert]).to eq("Save an Apify key first.")
  end
end
