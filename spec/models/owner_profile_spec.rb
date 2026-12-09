require "rails_helper"

# Contact profiles spec, section 3: at most one Owner profile, whatever saves it.
RSpec.describe OwnerProfile do
  def build_profile = OwnerProfile.new(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2")

  it "refuses a second Owner profile" do
    build_profile.save!

    expect(build_profile).not_to be_valid
    expect { build_profile.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    expect(OwnerProfile.count).to eq(1)
  end
end
