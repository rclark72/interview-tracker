require "rails_helper"

RSpec.describe ApifyKeyTest do
  it "says the key works, with this month's credit left" do
    stub_apify_key_test(limit: 5, spent: 1.25)

    result = described_class.call(ApifySpecHelpers::KEY)

    expect(result).to have_attributes(ok?: true, outcome: :credit_left, subject: "apify")
    expect(result.credit).to have_attributes(left: 3.75, limit: 5.0)
    expect(WebMock).to have_requested(:get, "#{ApifySpecHelpers::API}/users/me")
      .with(headers: { "Authorization" => "Bearer #{ApifySpecHelpers::KEY}" })
  end

  it "reports a wrong key" do
    stub_apify_key_test_refused

    expect(described_class.call("apify_api_wrong")).to have_attributes(ok?: false, outcome: :wrong_key)
    expect(WebMock).not_to have_requested(:get, "#{ApifySpecHelpers::API}/users/me/limits")
  end

  it "reports no credit left this month once spending reaches the limit" do
    stub_apify_key_test(limit: 5, spent: 5.02)

    result = described_class.call(ApifySpecHelpers::KEY)

    expect(result).to have_attributes(ok?: false, outcome: :no_credits)
    expect(result.credit).to have_attributes(left: 0, limit: 5.0)
  end

  it "says the key works while any credit is left, however little" do
    stub_apify_key_test(limit: 5, spent: 4.996)

    expect(described_class.call(ApifySpecHelpers::KEY)).to have_attributes(outcome: :credit_left)
  end

  it "tells no network apart" do
    stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_raise(SocketError.new("getaddrinfo failed"))

    expect(described_class.call(ApifySpecHelpers::KEY))
      .to have_attributes(ok?: false, outcome: :no_network, server_answered: false, server_said: "SocketError: getaddrinfo failed")

    stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_timeout

    expect(described_class.call(ApifySpecHelpers::KEY)).to have_attributes(outcome: :no_network, server_said: /execution expired/)
  end

  it "counts any other answer as Apify not reached, telling that it answered and what it said" do
    stub_request(:get, "#{ApifySpecHelpers::API}/users/me").to_return(**ApifySpecHelpers::APIFY_ERRORS.fetch(:rate_limited))

    expect(described_class.call(ApifySpecHelpers::KEY))
      .to have_attributes(outcome: :no_network, server_answered: true, server_said: "HTTP 429 rate-limit-exceeded: You have exceeded the rate limit of 60 requests per second")
  end
end
