require "rails_helper"

RSpec.describe Prefilter do
  def email(**attributes)
    Email.create!(email_attributes(**attributes))
  end

  def content(calendar_invite: false, text: "")
    Prefilter::KnownContent.new(calendar_invite:, text:)
  end

  def decide(email, **content_options)
    Prefilter.decide(email, content: content(**content_options))
  end

  describe ".decide" do
    it "passes mail from an ATS or scheduling host, matching subdomains" do
      decision = decide(email(from_address: "no-reply@us.greenhouse-mail.io", subject: "Hello"))

      expect(decision).to have_attributes(pass?: true, rule: "ats_host")
    end

    it "passes mail from a known Contact address" do
      Contact.create!(name: "Jo").tap { _1.add_address("Jo@Gmail.example") }.save!

      expect(decide(email(from_address: "jo@gmail.example"))).to have_attributes(pass?: true, rule: "known_contact")
    end

    it "passes mail from a known Company's domain" do
      Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.save!

      expect(decide(email(from_address: "anyone@acme.example"))).to have_attributes(pass?: true, rule: "known_company")
    end

    it "passes mail in a thread already linked to an Opportunity" do
      earlier = email(message_id: "<first@x>", thread_key: "<first@x>", from_address: "someone@else.example")
      Opportunity.start!(stage: "applied").emails << earlier

      reply = email(thread_key: "<first@x>", from_address: "stranger@else.example")
      unrelated = email(thread_key: "<other@x>", from_address: "stranger@else.example")

      expect(decide(reply)).to have_attributes(pass?: true, rule: "linked_thread")
      expect(decide(unrelated)).to have_attributes(pass?: false)
    end

    it "passes mail carrying a calendar invite" do
      invite = email(from_address: "jo@gmail.example", subject: "Lunch")

      expect(decide(invite, calendar_invite: true)).to have_attributes(pass?: true, rule: "calendar_invite")
    end

    it "stops a sender on the noise list, even when a keyword matches" do
      alert = email(from_address: "JobAlerts-NoReply@LinkedIn.com", subject: "30 new interview opportunities")

      expect(decide(alert, text: "Apply for this role")).to have_attributes(stop?: true, rule: "noise_list")
    end

    it "lets an always-pass rule win over the noise list" do
      Contact.new.tap { _1.add_address("messages-noreply@linkedin.com") }.save!

      expect(decide(email(from_address: "messages-noreply@linkedin.com"))).to have_attributes(pass?: true, rule: "known_contact")
    end

    it "passes on a keyword in the subject or the body, at the start of a word" do
      expect(decide(email(subject: "Next steps for your Interviews"))).to have_attributes(pass?: true, rule: "keyword")
      expect(decide(email(subject: "Hi"), text: "Are you open to new opportunities?")).to have_attributes(pass?: true, rule: "keyword")
      expect(decide(email(subject: "Our controller is out"), text: "Unprofessional")).to have_attributes(pass?: false)
    end

    it "stops anything else, naming no rule that passed it" do
      expect(decide(email(from_address: "news@shop.example", subject: "Winter sale"), text: "50% off")).to have_attributes(stop?: true, rule: "no_match")
    end
  end

  describe "the noise list" do
    it "holds the decided LinkedIn senders as exact addresses, without jobs-noreply" do
      expect(Prefilter.noise_senders).to include(
        "jobalerts-noreply@linkedin.com", "editors-noreply@linkedin.com", "messages-noreply@linkedin.com"
      )
      expect(Prefilter.noise_senders).not_to include("jobs-noreply@linkedin.com")
      expect(Prefilter.noise_senders).to all(match(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/))
    end
  end

  describe ".text_of and .calendar_part?" do
    it "reads only the text parts of a source, leaving out its headers" do
      text = Prefilter.text_of(file_fixture("emails/plain.eml").read)

      expect(text).to include("Could you do a call on Thursday")
      expect(text).not_to include("Message-ID")
    end

    it "finds a calendar part in a fetched source" do
      expect(Prefilter.calendar_part?(Mail.new(mail_with_calendar_part(ics)))).to be(true)
      expect(Prefilter.calendar_part?(Mail.new(file_fixture("emails/plain.eml").read))).to be(false)
    end
  end
end
