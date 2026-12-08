require "rails_helper"

# The made-up Emails committed in replay/synthetic/ for every full replay (spec section 13).
RSpec.describe "Replay's synthetic Emails" do
  let(:samples) { Replay::Samples.synthetic.to_a }

  it "is about ten labelled Emails, each marked synthetic" do
    expect(samples.size).to be_between(8, 14)
    expect(samples.map(&:label).uniq).to contain_exactly("interview", "lookalike")
    expect(samples).to all(have_attributes(synthetic: true, file: start_with("synthetic/")))
  end

  it "covers rejections, an offer, the owner withdrawing and an agency that names no client" do
    interview = samples.select(&:interview?)

    expect(interview.count { _1.stage == "rejected" }).to be >= 4
    expect(interview.map(&:stage)).to include("offer", "withdrawn", "screening", "interviewing")
    expect(interview.select { _1.company.nil? }).not_to be_empty
    expect(samples.select { _1.labelled_thread }.group_by(&:labelled_thread).values.map(&:size)).to include(be >= 2)
  end

  it "is fictional: every address is on a reserved example domain or an ATS host" do
    addresses = samples.flat_map { [ _1.headers.from[:address], *_1.headers.to, *_1.headers.cc ] }

    addresses.each do |address|
      domain = address.split("@").last
      expect(domain.end_with?(".example") || ExcludedDomains.reason_for(domain) == :ats).to be(true), address
    end
    expect(samples.flat_map(&:headers).map(&:to)).to all(include(Replay::Samples::SYNTHETIC_OWNER))
  end

  it "gets every interview Email past the prefilter, so the LLM sees each one" do
    out = StringIO.new

    status = Replay::PrefilterOnly.new(Replay::Samples.synthetic, owner_addresses: [ Replay::Samples::SYNTHETIC_OWNER ], out:).run

    expect(status).to eq(0), out.string
    expect(out.string).to include("Interview Emails: #{samples.count(&:interview?)} passed, 0 stopped")
  end
end
