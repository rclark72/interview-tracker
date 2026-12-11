require "rails_helper"

RSpec.describe Extraction::Candidates do
  def company(name, domain)
    Company.new(name:).tap { |company| company.add_domain(domain) }.tap(&:save!)
  end

  def agency(name, domain)
    Agency.new(name:).tap { |agency| agency.add_domain(domain) }.tap(&:save!)
  end

  def contact(address, employer: nil)
    Contact.new(employer:).tap { |contact| contact.add_address(address) }.tap(&:save!)
  end

  def email(**attributes)
    Email.create!(email_attributes(**attributes))
  end

  def link(opportunity, email)
    OpportunityEmail.create!(opportunity:, email:)
  end

  let(:acme) { company("Acme", "acme.example") }

  context "when the thread already links to Opportunities" do
    it "takes those, and only those, even when the sender's Company has others" do
      linked = Opportunity.start!(stage: :applied, company: acme)
      Opportunity.start!(company: acme)
      first = email(message_id: "<first@acme.example>", thread_key: "<first@acme.example>")
      link(linked, first)

      result = described_class.for(email(thread_key: "<first@acme.example>"))

      expect(result).to have_attributes(source: "thread", opportunities: [ linked ])
    end

    it "follows References and In-Reply-To across threads, and Gmail's thread id" do
      by_reference = Opportunity.start!(company: acme)
      by_gmail = Opportunity.start!(company: company("Initech", "initech.example"))
      link(by_reference, email(message_id: "<root@acme.example>", thread_key: "<root@acme.example>"))
      link(by_gmail, email(thread_key: "gmail-thread", gm_thrid: "1789"))

      replied = email(thread_key: "<other@x.example>", in_reply_to: "<root@acme.example>")
      in_gmail_thread = email(thread_key: "<different@x.example>", gm_thrid: "1789")

      expect(described_class.for(replied).opportunities).to eq([ by_reference ])
      expect(described_class.for(in_gmail_thread).opportunities).to eq([ by_gmail ])
    end

    it "keeps a linked Opportunity whatever its Stage, and names the one a merged one went into" do
      rejected = Opportunity.start!(stage: :rejected, company: acme)
      kept = Opportunity.start!(company: acme)
      merged = Opportunity.start!(company: acme, merged_into: kept)
      first = email(thread_key: "<t@acme.example>")
      link(rejected, first)
      link(merged, first)

      expect(described_class.for(email(thread_key: "<t@acme.example>")).opportunities).to eq([ rejected, kept ])
    end
  end

  context "when nothing in the thread is linked" do
    it "shortlists the open Opportunities of the sender's Company" do
      open_one = Opportunity.start!(stage: :screening, company: acme)
      ghosted = Opportunity.start!(stage: :applied, company: acme).tap { StageChanges.ghost!(_1, at: Time.current) }
      Opportunity.start!(stage: :rejected, company: acme)
      Opportunity.start!(company: company("Initech", "initech.example"))

      result = described_class.for(email(from_address: "jo@acme.example"))

      expect(result).to have_attributes(source: "shortlist", opportunities: [ open_one, ghosted ])
    end

    it "matches recipients too, but never the owner's own Inbox or a shared mail domain" do
      sent_to_acme = Opportunity.start!(company: acme)
      Opportunity.start!(company: company("Mailco", "mail.example"))
      email_from_owner = email(from_address: "owner@home.example", to_addresses: [ "jo@acme.example" ],
                               cc_addresses: [ "friend@gmail.com" ])

      expect(described_class.for(email_from_owner).opportunities).to eq([ sent_to_acme ])
    end

    it "shortlists by a known Contact's address, on any domain" do
      jo = contact("jo.recruits@gmail.com")
      theirs = Opportunity.start!(company: acme)
      Participant.create!(contact: jo, opportunity: theirs, part: :recruiter)

      expect(described_class.for(email(from_address: "jo.recruits@gmail.com")).opportunities).to eq([ theirs ])
    end

    it "shortlists an Agency's Opportunities by its domain, and its blank-Company ones through its people" do
      hays = agency("Hays", "hays.example")
      named = Opportunity.start!(company: acme, agency: hays)
      undisclosed = Opportunity.start!(agency: hays)
      recruiter = contact("pat@gmail.com", employer: hays)

      expect(described_class.for(email(from_address: "pat@hays.example")).opportunities).to eq([ named, undisclosed ])
      expect(described_class.for(email(from_address: recruiter.addresses.first.address)).opportunities).to eq([ undisclosed ])
    end

    it "shortlists the open Opportunities of a Company the subject or text names, as a whole word" do
      clover = company("Clover Health", "cloverhealth.example")
      theirs = Opportunity.start!(stage: :screening, company: clover)
      Opportunity.start!(company: company("Acm", "acm.example"))

      from_agency = email(from_address: "interviews@agency.example",
                          subject: "Your interview at clover health is complete")
      from_board = email(from_address: "jobs@board.example", subject: "Application sent",
                         prepared_text: "Your application was sent to Clover Health.")

      expect(described_class.for(from_agency).opportunities).to eq([ theirs ])
      expect(described_class.for(from_board).opportunities).to eq([ theirs ])
      expect(described_class.for(email(from_address: "jo@board.example", subject: "Acme news")).opportunities).to eq([])
    end

    it "knows a Company the text names without its legal suffix or punctuation (ADR 0004)" do
      initech = company("Initech, Inc.", "initech.example")
      theirs = Opportunity.start!(stage: :screening, company: initech)
      Opportunity.start!(company: company("Inc", "inc.example"))

      from_board = email(from_address: "jobs@board.example", subject: "Application sent",
                         prepared_text: "Your application was sent to INITECH.")

      expect(described_class.for(from_board).opportunities).to eq([ theirs ])
    end

    it "is empty when nobody on the Email is known" do
      Opportunity.start!(company: acme)

      result = described_class.for(email(from_address: "someone@unknown.example"))

      expect(result).to have_attributes(source: "shortlist", opportunities: [], empty?: true)
    end
  end
end
