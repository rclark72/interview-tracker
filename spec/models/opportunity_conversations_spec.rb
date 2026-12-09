require "rails_helper"

RSpec.describe OpportunityConversations do
  let(:acme) { Opportunity.start!(stage: "screening", company: Company.create!(name: "Acme")) }
  let(:globex) { Opportunity.start!(stage: "applied", company: Company.create!(name: "Globex")) }

  def email(thread_key:, at:, **attributes)
    Email.create!(email_attributes(thread_key:, sent_at: Time.utc(2026, 12, 1, at), **attributes))
  end

  def link(email, *opportunities)
    opportunities.each { OpportunityEmail.create!(opportunity: _1, email:) }
    email
  end

  def conversations(opportunity = acme)
    described_class.new(opportunity).conversations
  end

  it "holds every Email of each Conversation with a related Email, the owner's replies included" do
    ask = link(email(thread_key: "<t1>", at: 9, processing_state: :checked, relevant: true), acme)
    reply = email(thread_key: "<t1>", at: 10, direction: :sent, from_address: "owner@home.example")
    email(thread_key: "<unrelated>", at: 11)

    expect(conversations.map { _1.messages.map(&:email) }).to eq([ [ reply, ask ] ])
  end

  it "puts the Conversation with the latest message first, and the newest message first inside each" do
    old_start = link(email(thread_key: "<old>", at: 8, subject: "Role at Acme"), acme)
    new_start = link(email(thread_key: "<new>", at: 9), acme)
    old_reply = email(thread_key: "<old>", at: 12, direction: :sent, subject: "Re: Role at Acme")

    expect(conversations.map { _1.messages.map(&:email) }).to eq([ [ old_reply, old_start ], [ new_start ] ])
    expect(conversations.first.latest.email).to eq(old_reply)
    expect(conversations.first.subject).to eq("Role at Acme")
  end

  it "keeps a thread in another Inbox apart, even under the same thread key" do
    link(email(thread_key: "<t1>", at: 9), acme)
    other_inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example")
    email(thread_key: "<t1>", at: 10, inbox: other_inbox)

    expect(conversations.sole.size).to eq(1)
  end

  it "says what each message is to this Opportunity, and which others share the Conversation" do
    ours = link(email(thread_key: "<t1>", at: 9, processing_state: :checked, relevant: true), acme)
    theirs = link(email(thread_key: "<t1>", at: 10, processing_state: :checked, relevant: true), globex)
    lookalike = email(thread_key: "<t1>", at: 11, processing_state: :checked, relevant: false, relevance_reason: "Alert")
    filtered = email(thread_key: "<t1>", at: 12, processing_state: :filtered, prefilter_rule: "no_match")
    unchecked = email(thread_key: "<t1>", at: 13)
    sent = email(thread_key: "<t1>", at: 14, direction: :sent)

    conversation = conversations.sole
    relations = conversation.messages.to_h { [ _1.email, _1.relation(acme) ] }
    expect(relations).to eq(ours => :related, theirs => :elsewhere, lookalike => :lookalike, filtered => :filtered,
                            unchecked => :unchecked, sent => :sent)
    expect(conversation.others).to eq([ globex ])
    expect(conversations(globex).sole.others).to eq([ acme ])
  end

  it "names the Opportunity a merged-away one went into" do
    link(email(thread_key: "<t1>", at: 9), acme, globex)
    kept = Opportunity.start!(stage: "applied", company: Company.create!(name: "Globex Inc"))
    globex.update_columns(merged_into_id: kept.id)

    expect(conversations.sole.others).to eq([ kept ])
  end

  it "has none without a related Email" do
    expect(conversations).to eq([])
  end
end
