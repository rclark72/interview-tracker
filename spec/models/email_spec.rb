require "rails_helper"

RSpec.describe Email do
  def build(**attributes)
    Email.new(email_attributes(message_id: "<a@b>", from_address: "Jo@Acme.example", **attributes))
  end

  it "is unique by Message-ID and normalizes the sender" do
    build.save!

    expect(build).not_to be_valid
    expect(Email.first.from_domain).to eq("acme.example")
  end

  it "is a Lookalike when checked and not relevant" do
    expect(build(processing_state: :checked, relevant: false, relevance_reason: "job alert")).to be_lookalike
    expect(build(processing_state: :checked)).not_to be_valid
  end

  it "is a Filtered email only with the rule that stopped it and no body" do
    expect(build(processing_state: :filtered, prefilter_rule: "noise_list")).to be_valid
    expect(build(processing_state: :filtered)).not_to be_valid
    expect(build(processing_state: :filtered, prefilter_rule: "no_match", raw_source: "body")).not_to be_valid
  end

  describe "#gmail_url" do
    it "links a Gmail message to its original by Gmail's message id, in hex" do
      gmail = Inbox.create!(provider: :gmail, address: "owner@gmail.example")
      email = Email.new(email_attributes(inbox: gmail, gm_msgid: "1784326458931046917"))

      expect(email.gmail_url).to eq("https://mail.google.com/mail/u/owner%40gmail.example/#all/18c33375ebea6a05")
    end

    it "has none for a Fastmail message" do
      expect(Email.new(email_attributes).gmail_url).to be_nil
    end
  end
end
