require "rails_helper"

RSpec.describe BrandfetchTest do
  let(:logo_url) { "https://cdn.brandfetch.io/domain/brandfetch.com?c=bf-client-id" }

  it "says logos work when the known logo comes back as an image" do
    stub_request(:get, logo_url).to_return(status: 200, headers: { "Content-Type" => "image/webp" }, body: "RIFF....WEBP")

    result = BrandfetchTest.call("bf-client-id")

    expect(result).to have_attributes(ok?: true, outcome: :logos_work, subject: "brandfetch")
  end

  it "doesn't count a page that isn't an image as logos working" do
    stub_request(:get, logo_url).to_return(status: 200, headers: { "Content-Type" => "text/html; charset=utf-8" }, body: "<html>")

    result = BrandfetchTest.call("bf-client-id")

    expect(result).to have_attributes(ok?: false, outcome: :rejected, server_said: "HTTP 200 text/html")
  end

  it "sends the Referer a browser showing logos here would" do
    stub = stub_request(:get, logo_url).with(headers: { "Referer" => "http://localhost:3000/" })
                                       .to_return(status: 200, headers: { "Content-Type" => "image/svg+xml" })

    BrandfetchTest.call("bf-client-id", referer: "http://localhost:3000/")

    expect(stub).to have_been_requested
  end

  # Brandfetch's x-bf-error reasons, as its CDN answers them
  # (https://docs.brandfetch.com/logo-api/overview.md; docs/onboarding-spec.md section 5).
  {
    "client_id_required" => 302,
    "client_id_invalid_signature" => 403,
    "hotlink_blocked" => 302,
    "quota_exceeded" => 429
  }.each do |reason, status|
    it "reports Brandfetch rejecting the client ID with #{reason}" do
      stub_request(:get, logo_url)
        .to_return(status:, headers: { "x-bf-error" => reason, "Location" => "https://brandfetch.com/fallback.svg" })

      result = BrandfetchTest.call("bf-client-id")

      expect(result).to have_attributes(ok?: false, outcome: :rejected, server_said: reason)
    end
  end

  it "tells no network apart" do
    stub_request(:get, logo_url).to_raise(SocketError.new("getaddrinfo failed"))

    expect(BrandfetchTest.call("bf-client-id")).to have_attributes(ok?: false, outcome: :no_network, server_said: "getaddrinfo failed")

    stub_request(:get, logo_url).to_timeout

    expect(BrandfetchTest.call("bf-client-id")).to have_attributes(ok?: false, outcome: :no_network, server_said: "execution expired")
  end
end
