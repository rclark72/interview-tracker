require "rails_helper"

RSpec.describe BrandColour do
  def pages(map)
    ->(url) { (body = map[url]) && BrandColour::Page.new(url:, body:) }
  end

  it "reads the homepage's theme-color" do
    fetcher = pages("https://acme.com" => %(<head><meta content="#0F8A6A" name="theme-color"></head>))

    expect(described_class.new(fetcher:).call("https://acme.com")).to eq("#0f8a6a")
  end

  it "falls back to the web manifest's theme_color" do
    fetcher = pages("https://acme.com/" => %(<link rel="manifest" href="/site.webmanifest">),
                    "https://acme.com/site.webmanifest" => { theme_color: "#7a4cc2" }.to_json)

    expect(described_class.new(fetcher:).call("https://acme.com/")).to eq("#7a4cc2")
  end

  it "declines a colour too pale or too dark for a band, and none at all" do
    expect(described_class.normalize("#ffffff")).to be_nil
    expect(described_class.normalize("#000")).to be_nil
    expect(described_class.normalize("rgb(1,2,3)")).to be_nil
    expect(described_class.normalize("#c2185b")).to eq("#c2185b")
    expect(described_class.new(fetcher: pages("https://acme.com" => "<html></html>")).call("https://acme.com")).to be_nil
  end

  it "never fetches a private address" do
    expect(described_class.new.call("http://127.0.0.1/")).to be_nil
    expect(described_class.new.call("http://localhost:3000/")).to be_nil
  end
end
