require "rails_helper"

RSpec.describe OpportunitiesHelper, type: :helper do
  describe "#short_url" do
    it "drops the scheme and www, and marks a left-out query or fragment" do
      expect(helper.short_url("https://www.example.com/")).to eq("example.com")
      expect(helper.short_url("http://example.com/jobs/1")).to eq("example.com/jobs/1")
      expect(helper.short_url("https://example.com/jobs?id=1")).to eq("example.com/jobs…")
      expect(helper.short_url("https://example.com/#top")).to eq("example.com…")
    end

    it "cuts a long host and path to 40 characters" do
      shown = helper.short_url("https://click.mailer.example.com/ls/click/abcdefghijklmnopqrstuvwxyz")
      expect(shown).to eq("click.mailer.example.com/ls/click/abcde…")
      expect(shown.length).to eq(40)
    end
  end

  describe "#message_text" do
    def hrefs(text) = Nokogiri::HTML.fragment(helper.message_text(text)).css("a").map { _1["href"] }

    it "leaves out punctuation that ends a sentence or closes a bracket" do
      expect(hrefs("See https://a.example/x. Or (https://b.example/y), or [https://c.example/z]!"))
        .to eq(%w[https://a.example/x https://b.example/y https://c.example/z])
    end

    it "keeps brackets that belong to the address" do
      expect(hrefs("Read https://en.wikipedia.org/wiki/Rust_(language).")).to eq([ "https://en.wikipedia.org/wiki/Rust_(language)" ])
    end

    it "escapes the text around the links and links nothing else" do
      html = helper.message_text("<b>hi</b> & mailto:jo@example.com")
      expect(html).to eq("&lt;b&gt;hi&lt;/b&gt; &amp; mailto:jo@example.com")
    end
  end
end
