require "rails_helper"

RSpec.describe ContactProfile do
  describe ".normalize_url" do
    it "turns any linkedin.com/in/ address into https://www.linkedin.com/in/<slug>" do
      {
        "https://www.linkedin.com/in/fixture-1" => "https://www.linkedin.com/in/fixture-1",
        "  linkedin.com/in/fixture-1/ " => "https://www.linkedin.com/in/fixture-1",
        "http://uk.linkedin.com/in/Fixture-1?trk=people-guest" => "https://www.linkedin.com/in/fixture-1",
        "https://www.linkedin.com/in/fixture-1/details/experience/#top" => "https://www.linkedin.com/in/fixture-1",
        "www.linkedin.com/in/fixture-%C3%A9" => "https://www.linkedin.com/in/fixture-%C3%A9"
      }.each { |pasted, normal| expect(described_class.normalize_url(pasted)).to eq(normal), pasted }
    end

    it "refuses anything but a LinkedIn profile address" do
      [ "", "fixture-1", "https://www.linkedin.com/company/fixture-company-1", "https://www.linkedin.com/in/",
        "https://notlinkedin.com/in/fixture-1", "https://linkedin.com.example/in/fixture-1", "ftp://linkedin.com/in/x",
        "https://www.linkedin.com/pub/fixture-1" ].each do |pasted|
        expect(described_class.normalize_url(pasted)).to be_nil, pasted
      end
    end
  end
end
