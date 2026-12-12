require "rails_helper"

# Every rule of release one spec section 9 that this slice covers, driven by canned answers.
RSpec.describe ExtractionApplier do
  let!(:acme) { Company.new(name: "Acme").tap { _1.add_domain("acme.example") }.tap(&:save!) }

  def email(**attributes)
    Email.create!(email_attributes(raw_source: "From: jo@acme.example\r\n\r\nHello", from_address: "jo@acme.example",
                                   to_addresses: [ spec_inbox.address ], sent_at: Time.utc(2026, 12, 3, 9), **attributes))
  end

  let(:source) { email }

  def entry(match: "new", confidence: "high", company: { "name" => "Acme", "domain" => "acme.example" },
            agency: { "name" => nil, "domain" => nil }, role: {}, stage_change: nil, participants: [], interviews: [])
    {
      "match" => { "id" => match.to_s, "confidence" => confidence },
      "company" => company, "agency" => agency,
      "role" => ExtractionApplier::ROLE_FIELDS.keys.index_with(nil).merge(role),
      "stage_change" => stage_change, "participants" => participants, "interviews" => interviews, "follow_ups" => [],
      "completed_follow_ups" => []
    }
  end

  def person(name, email = nil, part: "recruiter", works_for: nil)
    { "name" => name, "email" => email, "part" => part, "works_for" => works_for }
  end

  def interview(id: "new", kind: "phone_screen", status: "scheduled", starts_at: nil, time_zone: nil,
                duration_minutes: nil, reschedule_needed: false, people: [], confidence: "high")
    { "id" => id.to_s, "kind" => kind, "status" => status, "starts_at" => starts_at, "time_zone" => time_zone,
      "duration_minutes" => duration_minutes, "reschedule_needed" => reschedule_needed, "people" => people,
      "confidence" => confidence }
  end

  def stage_change(stage, confidence: "high")
    { "stage" => stage, "supporting_sentence" => "The Email says so.", "confidence" => confidence }
  end

  def apply(*entries, relevant: true, reason: "A recruiter writes about a role.", candidates: nil, to: source)
    candidates ||= entries.filter_map { _1.dig("match", "id") }.reject { _1 == "new" }.map(&:to_i)
    extraction = Extraction.create!(email: to, kind: :main, provider: "anthropic", model: "claude-haiku-5-5",
                                    prompt_version: Extraction::Prompt::VERSION, input: "x", candidate_ids: candidates,
                                    candidate_source: :shortlist,
                                    answer: { "relevant" => relevant, "reason" => reason, "opportunities" => entries })
    described_class.call(extraction)
  end

  describe "Lookalikes" do
    it "marks an irrelevant Email checked with the reason, and changes nothing" do
      expect { apply(relevant: false, reason: "A job alert.") }.not_to change(Opportunity, :count)

      expect(source.reload).to have_attributes(processing_state: "checked", relevant: false, relevance_reason: "A job alert.")
      expect(source).to be_lookalike
    end

    it "treats a bulk Email naming several new openings as a mailshot" do
      bulk = email(bulk: true)

      expect { apply(entry, entry, to: bulk) }.not_to change(Opportunity, :count)

      expect(bulk.reload).to be_lookalike
      expect(bulk.relevance_reason).to eq(ExtractionApplier::NOT_PERSONAL)
    end

    it "treats an Email naming several new openings that wasn't sent to the owner as a mailshot" do
      bcc = email(to_addresses: [ "list@jobs.example" ])

      expect { apply(entry, entry, to: bcc) }.not_to change(Opportunity, :count)

      expect(bcc.reload).to be_lookalike
    end
  end

  describe "starting and matching Opportunities" do
    it "starts a Prospect for a new opening, linked to the Email and the Company found by domain" do
      opportunity = apply(entry(role: { "title" => "Staff Engineer" })).sole

      expect(opportunity).to have_attributes(stage: "prospect", company: acme, role_title: "Staff Engineer")
      expect(opportunity.emails).to eq([ source ])
      expect(opportunity.stage_changes.sole).to have_attributes(from_stage: nil, to_stage: "prospect", cause: "email",
                                                                email: source, changed_at: source.sent_at)
      expect(source.reload).to have_attributes(processing_state: "checked", relevant: true)
      expect(Flag.count).to eq(0)
    end

    it "starts one Prospect per opening when written to the owner personally" do
      openings = apply(entry(role: { "title" => "Staff Engineer" }), entry(role: { "title" => "Engineering Manager" }))

      expect(openings.map(&:role_title)).to eq([ "Staff Engineer", "Engineering Manager" ])
      expect(openings.map(&:stage)).to all(eq("prospect"))
      expect(source.reload.opportunities).to match_array(openings)
    end

    it "starts a new Opportunity at the Stage the Email names" do
      opportunity = apply(entry(stage_change: stage_change("applied"))).sole

      expect(opportunity.stage).to eq("applied")
      expect(opportunity.stage_changes.sole.to_stage).to eq("applied")
    end

    it "applies the Email to the candidate it matches" do
      opportunity = Opportunity.start!(stage: :applied, company: acme)

      expect(apply(entry(match: opportunity.id))).to eq([ opportunity ])
      expect(opportunity.emails).to eq([ source ])
      expect(Opportunity.count).to eq(1)
    end

    it "finds a Company by name when its domain isn't known, and fills its empty domains" do
      initech = Company.create!(name: "Initech")

      opportunity = apply(entry(company: { "name" => "INITECH", "domain" => "initech.example" })).sole

      expect(opportunity.company).to eq(initech)
      expect(initech.reload.domain_names).to eq([ "initech.example" ])
      expect(Flag.count).to eq(0)
    end

    it "makes one Company of names that differ only in legal suffix, punctuation and case (ADR 0004)" do
      acme.destroy!
      names = [ "Acme", "Acme, Inc.", "ACME Inc" ]

      opportunities = names.map { |name| apply(entry(company: { "name" => name, "domain" => nil }), to: email).sole }

      expect(Company.sole).to have_attributes(name: "Acme")
      expect(opportunities.map(&:company).uniq).to eq([ Company.sole ])
      expect(Flag.where(reason: "new_company").count).to eq(1)
    end

    it "keeps a Company whose name is only punctuation, and finds it by that name again" do
      acme.destroy!

      opportunities = 2.times.map { apply(entry(company: { "name" => "—", "domain" => nil }), to: email).sole }

      expect(Company.sole).to have_attributes(name: "—")
      expect(opportunities.map(&:company).uniq).to eq([ Company.sole ])
    end

    it "finds an Agency by name with a legal suffix and punctuation aside" do
      hunters = Agency.create!(name: "Hunters Recruitment Ltd.")

      opportunity = apply(entry(company: { "name" => nil, "domain" => nil },
                                agency: { "name" => "Hunters Recruitment, LTD", "domain" => nil })).sole

      expect(opportunity.agency).to eq(hunters)
      expect(Agency.count).to eq(1)
    end

    it "never keeps an applicant tracking or personal mail domain on a Company" do
      opportunity = apply(entry(company: { "name" => "Globex", "domain" => "gmail.com" })).sole

      expect(opportunity.company).to have_attributes(name: "Globex", domain_names: [])
    end

    it "starts an undisclosed Company's Opportunity blank, linked to the Agency, with its hint" do
      opportunity = apply(entry(company: { "name" => nil, "domain" => nil },
                                agency: { "name" => "Hunters", "domain" => "hunters.example" },
                                role: { "other_details" => "A Series B fintech in Austin" })).sole

      expect(opportunity.company).to be_nil
      expect(opportunity.agency).to have_attributes(name: "Hunters", domain_names: [ "hunters.example" ])
      expect(opportunity.role_other_details).to eq("A Series B fintech in Austin")
      expect(opportunity.display_name).to eq("Hunters")
    end
  end

  describe "fields, Locked fields and Suggested changes" do
    let(:opportunity) { Opportunity.start!(stage: :applied, company: acme, role_title: "Staff Engineer") }

    it "fills empty fields" do
      apply(entry(match: opportunity.id, role: { "level" => "L6", "employment_type" => "full_time",
                                                 "posting_link" => "https://acme.example/jobs/1" }))

      expect(opportunity.reload).to have_attributes(role_level: "L6", role_employment_type: "full_time",
                                                    role_posting_url: "https://acme.example/jobs/1")
      expect(SuggestedChange.count).to eq(0)
    end

    it "treats an empty role field as not stated" do
      apply(entry(match: opportunity.id, role: { "title" => "", "level" => "" }))

      expect(opportunity.reload).to have_attributes(role_title: "Staff Engineer", role_level: nil)
      expect(SuggestedChange.count).to eq(0)
    end

    it "fills empty fields on a final Opportunity too" do
      StageChanges.read_from_email(opportunity, :rejected, email: email)

      apply(entry(match: opportunity.id, role: { "compensation" => "$200k" }))

      expect(opportunity.reload).to have_attributes(role_compensation: "$200k", stage: "rejected")
    end

    it "suggests a change for a field that already has a value, once per value" do
      2.times { apply(entry(match: opportunity.id, role: { "title" => "Principal Engineer" }), to: email) }

      expect(opportunity.reload.role_title).to eq("Staff Engineer")
      expect(opportunity.suggested_changes.sole).to have_attributes(field_name: "role_title", state: "open",
                                                                    proposed_value: "Principal Engineer")
    end

    it "changes nothing when the Email agrees with the value" do
      apply(entry(match: opportunity.id, role: { "title" => "Staff Engineer" }))

      expect(SuggestedChange.count).to eq(0)
    end

    it "suggests a change for a Locked field even when it is empty" do
      opportunity.edit_by_hand!(:role_location, "")

      apply(entry(match: opportunity.id, role: { "location" => "Remote" }))

      expect(opportunity.reload.role_location).to be_nil
      expect(opportunity.suggested_changes.sole).to have_attributes(field_name: "role_location", proposed_value: "Remote")
    end

    it "fills a field again once the owner unlocks it and it is empty" do
      opportunity.edit_by_hand!(:role_location, "")
      opportunity.unlock_field!(:role_location)

      apply(entry(match: opportunity.id, role: { "location" => "Remote" }))

      expect(opportunity.reload.role_location).to eq("Remote")
    end

    it "fills a blank Company when the Email reveals it, and suggests one when it differs" do
      blank = Opportunity.start!(stage: :screening, agency: Agency.create!(name: "Hunters"))
      initech = Company.create!(name: "Initech")

      apply(entry(match: blank.id, company: { "name" => "Acme", "domain" => "acme.example" }))
      apply(entry(match: blank.id, company: { "name" => "Initech", "domain" => nil }), to: email)

      expect(blank.reload.company).to eq(acme)
      expect(blank.suggested_changes.sole).to have_attributes(field_name: "company_id", proposed_value: initech.id.to_s)
    end
  end

  describe "Flags" do
    it "flags a low-confidence match" do
      opportunity = Opportunity.start!(stage: :applied, company: acme)

      apply(entry(match: opportunity.id, confidence: "low"))

      expect(opportunity.flags.sole).to have_attributes(reason: "low_confidence", change_kind: "matched",
                                                        email: source, state: "open")
    end

    it "flags a new Opportunity started on a low-confidence match" do
      opportunity = apply(entry(confidence: "low")).sole

      expect(opportunity.flags.sole).to have_attributes(reason: "low_confidence", change_kind: "created")
    end

    it "flags a new Company and a new Agency" do
      opportunity = apply(entry(company: { "name" => "Globex", "domain" => "globex.example" },
                                agency: { "name" => "Hunters", "domain" => "hunters.example" })).sole

      expect(opportunity.company.flags.sole).to have_attributes(reason: "new_company", change_kind: "created", after_value: "Globex")
      expect(opportunity.agency.flags.sole).to have_attributes(reason: "new_agency", change_kind: "created", after_value: "Hunters")
      expect(opportunity.flags).to be_empty
    end

    it "flags the match when the shortlist had more than one candidate" do
      chosen = Opportunity.start!(stage: :applied, company: acme)
      other = Opportunity.start!(stage: :applied, company: acme)

      apply(entry(match: chosen.id), candidates: [ chosen.id, other.id ])

      expect(chosen.flags.sole).to have_attributes(reason: "several_candidates", change_kind: "matched")
      expect(other.flags).to be_empty
    end

    it "flags a move to Offer, Rejected or Withdrawn with the Stage before and after" do
      %w[offer rejected withdrawn].each do |stage|
        opportunity = Opportunity.start!(stage: :interviewing, company: acme)

        apply(entry(match: opportunity.id, stage_change: stage_change(stage)), to: email)

        expect(opportunity.reload.stage).to eq(stage)
        expect(opportunity.flags.sole).to have_attributes(reason: "offer_or_final_stage", change_kind: "stage",
                                                          field_name: "stage", before_value: "interviewing", after_value: stage)
      end
    end

    it "flags a low-confidence Stage change but not an ordinary one" do
      sure = Opportunity.start!(stage: :applied, company: acme, role_title: "Data Engineer")
      unsure = Opportunity.start!(stage: :applied, company: acme, role_title: "Product Designer")

      apply(entry(match: sure.id, stage_change: stage_change("screening")))
      apply(entry(match: unsure.id, stage_change: stage_change("screening", confidence: "low")), to: email)

      expect(sure.flags).to be_empty
      expect(unsure.flags.sole).to have_attributes(reason: "low_confidence", change_kind: "stage",
                                                   before_value: "applied", after_value: "screening")
    end

    it "flags a new Opportunity that starts at a final Stage" do
      opportunity = apply(entry(stage_change: stage_change("rejected"))).sole

      expect(opportunity.flags.sole).to have_attributes(reason: "offer_or_final_stage", before_value: nil, after_value: "rejected")
    end
  end

  # The Stage rules themselves are StageChanges'; these check what the applier does with each reading.
  describe "Stages" do
    it "moves forward, skipping Stages when the Email says so" do
      opportunity = Opportunity.start!(stage: :applied, company: acme)

      apply(entry(match: opportunity.id, stage_change: stage_change("interviewing")))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.reorder(:id).last).to have_attributes(from_stage: "applied", to_stage: "interviewing",
                                                                cause: "email", email: source)
    end

    it "reads Interviewing as Screening when the Email's only Interviews are phone screens" do
      opportunity = apply(entry(stage_change: stage_change("interviewing"), interviews: [ interview ])).sole

      expect(opportunity.stage).to eq("screening")
      expect(opportunity.stage_changes.sole).to have_attributes(from_stage: nil, to_stage: "screening")
    end

    it "reads a recruiter's invite that names no one from the hiring team as a phone screen and Screening" do
      opportunity = apply(entry(stage_change: stage_change("interviewing"),
                                participants: [ person("Jo", "Jo@acme.example") ],
                                interviews: [ interview(kind: "other", status: "proposed") ])).sole

      expect(opportunity.stage).to eq("screening")
      expect(opportunity.interviews.sole.kind).to eq("phone_screen")
    end

    it "keeps the kind when someone from the hiring team is named" do
      opportunity = apply(entry(stage_change: stage_change("interviewing"),
                                participants: [ person("Jo", "jo@acme.example"), person("Sam", part: "hiring_manager") ],
                                interviews: [ interview(kind: "other", status: "proposed") ])).sole

      expect(opportunity.stage).to eq("interviewing")
      expect(opportunity.interviews.sole.kind).to eq("other")
    end

    it "keeps the kind when the invite didn't come from the recruiter" do
      opportunity = apply(entry(stage_change: stage_change("interviewing"),
                                participants: [ person("Kim", "kim@acme.example") ],
                                interviews: [ interview(kind: "other", status: "proposed") ])).sole

      expect(opportunity.interviews.sole.kind).to eq("other")
    end

    it "keeps a technical round a recruiter sets up as technical" do
      opportunity = apply(entry(stage_change: stage_change("interviewing"),
                                participants: [ person("Jo", "jo@acme.example") ],
                                interviews: [ interview(kind: "technical", status: "proposed") ])).sole

      expect(opportunity.stage).to eq("interviewing")
      expect(opportunity.interviews.sole.kind).to eq("technical")
    end

    it "keeps Interviewing when the Email names an Interview past the screen" do
      opportunity = Opportunity.start!(stage: :screening, company: acme)

      apply(entry(match: opportunity.id, stage_change: stage_change("interviewing"),
                  interviews: [ interview, interview(kind: "technical") ]))

      expect(opportunity.reload.stage).to eq("interviewing")
    end

    it "keeps the Email on the Opportunity when the rules refuse its Stage" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)

      apply(entry(match: opportunity.id, stage_change: stage_change("screening")))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.count).to eq(1)
      expect(source.reload.opportunities).to eq([ opportunity ])
    end

    it "reopens a Ghosted Opportunity on a related Email that names no Stage" do
      opportunity = Opportunity.start!(stage: :screening, company: acme)
      StageChanges.ghost!(opportunity, at: Time.current)

      apply(entry(match: opportunity.id))

      expect(opportunity.reload.stage).to eq("screening")
      expect(opportunity.stage_changes.reorder(:id).last).to have_attributes(from_stage: "ghosted", to_stage: "screening", email: source)
    end
  end

  describe "Contacts and Participants" do
    let(:opportunity) { Opportunity.start!(stage: :applied, company: acme) }

    it "makes a Contact for a new address, with their part and the Company of their domain" do
      apply(entry(match: opportunity.id, participants: [ person("Jo Recruiter", "Jo@Acme.example") ]))

      contact = Contact.sole
      expect(contact).to have_attributes(name: "Jo Recruiter", employer: acme)
      expect(contact.addresses.map(&:address)).to eq([ "jo@acme.example" ])
      expect(opportunity.participants.sole).to have_attributes(contact:, part: "recruiter")
    end

    it "reuses the Contact with that address and fills their blank name" do
      known = Contact.new.tap { _1.add_address("jo@acme.example") }.tap(&:save!)

      apply(entry(match: opportunity.id, participants: [ person("Jo Recruiter", "jo@acme.example") ]))

      expect(Contact.sole).to eq(known)
      expect(known.reload.name).to eq("Jo Recruiter")
    end

    it "reuses a Contact known only by name who is already on that Opportunity" do
      sam = Contact.create!(name: "Sam Engineer")
      opportunity.participants.create!(contact: sam, part: :interviewer)

      apply(entry(match: opportunity.id, participants: [ person("sam engineer", part: "hiring_manager") ]))

      expect(Contact.sole).to eq(sam)
      expect(opportunity.participants.map(&:part)).to contain_exactly("interviewer", "hiring_manager")
    end

    it "gives no other part to a Contact whose parts the owner set by hand there" do
      jo = Contact.new(name: "Jo Recruiter", employer: acme).tap { _1.add_address("jo@acme.example") }.tap(&:save!)
      opportunity.participants.create!(contact: jo, part: :interviewer)
      opportunity.set_parts_by_hand!(jo, [ "recruiter" ])

      apply(entry(match: opportunity.id, participants: [ person("Jo Recruiter", "jo@acme.example", part: "hiring_manager") ]))

      expect(opportunity.participants.reload.map(&:part)).to eq([ "recruiter" ])
    end

    it "reuses a Contact known only by name who works at that Company" do
      sam = Contact.create!(name: "Sam Engineer", employer: acme)

      apply(entry(match: opportunity.id, participants: [ person("Sam Engineer", part: "interviewer") ]))

      expect(Contact.sole).to eq(sam)
      expect(opportunity.contacts).to eq([ sam ])
    end

    it "makes a new Contact when the name only matches someone elsewhere" do
      globex = Company.create!(name: "Globex")
      elsewhere = Contact.create!(name: "Sam Engineer", employer: globex)

      apply(entry(match: opportunity.id, participants: [ person("Sam Engineer", part: "interviewer") ]))

      expect(Contact.count).to eq(2)
      expect(opportunity.contacts.sole).not_to eq(elsewhere)
      expect(opportunity.contacts.sole.addresses).to be_empty
    end

    it "adds a later address to the Contact known only by name" do
      sam = Contact.create!(name: "Sam Engineer")
      opportunity.participants.create!(contact: sam, part: :interviewer)

      apply(entry(match: opportunity.id, participants: [ person("Sam Engineer", "sam@acme.example", part: "interviewer") ]))

      expect(Contact.sole).to eq(sam)
      expect(sam.addresses.reload.map(&:address)).to eq([ "sam@acme.example" ])
    end

    it "never adds an address to a namesake who already has a different one, but merges them automatically at one Company, " \
       "with the Email" do
      sam = Contact.new(name: "Sam Engineer", employer: acme).tap { _1.add_address("sam@acme.example") }.tap(&:save!)

      apply(entry(match: opportunity.id, participants: [ person("Sam Engineer", "sam.e@acme.example", part: "interviewer") ]))

      expect(Contact.count).to eq(2)
      expect(Merge.sole).to have_attributes(kept: sam, automatic: true, email: source)
      expect(Flag.find_by(reason: "automatic_merge")).to have_attributes(email: source, opportunity:)
      expect(sam.addresses.reload.map(&:address)).to contain_exactly("sam@acme.example", "sam.e@acme.example")
      expect(sam.participants.map(&:opportunity)).to eq([ opportunity ])
    end

    it "takes who they work for from the Email when their address doesn't say" do
      hunters = Agency.create!(name: "Hunters")

      apply(entry(match: opportunity.id, participants: [ person("Pat", "pat@gmail.com", works_for: "hunters") ]))

      expect(Contact.sole.employer).to eq(hunters)
    end

    it "knows who they work for by name with a legal suffix and punctuation aside" do
      hunters = Agency.create!(name: "Hunters Ltd.")

      apply(entry(match: opportunity.id, participants: [ person("Pat", "pat@gmail.com", works_for: "HUNTERS") ]))

      expect(Contact.sole.employer).to eq(hunters)
    end

    it "never makes the owner a Contact" do
      apply(entry(match: opportunity.id, participants: [ person("Me", spec_inbox.address, part: "interviewer") ]))

      expect(Contact.count).to eq(0)
    end
  end

  describe "Interviews read from the Email" do
    let(:opportunity) { Opportunity.start!(stage: :screening, company: acme) }

    it "makes a scheduled Interview for a firm time" do
      apply(entry(match: opportunity.id, interviews: [
        interview(starts_at: "2026-12-15T10:00:00-08:00", time_zone: "America/Los_Angeles", duration_minutes: 30)
      ]))

      expect(opportunity.interviews.sole).to have_attributes(
        kind: "phone_screen", status: "scheduled", starts_at: Time.utc(2026, 12, 15, 18),
        time_zone: "America/Los_Angeles", duration_minutes: 30, calendar_uid: nil
      )
    end

    it "makes a proposed Interview when there is no firm time, whatever the reading says" do
      apply(entry(match: opportunity.id, interviews: [ interview(status: "scheduled", starts_at: nil) ]))

      expect(opportunity.interviews.sole).to have_attributes(status: "proposed", starts_at: nil)
    end

    it "keeps a time the Email only proposes off the Interview" do
      apply(entry(match: opportunity.id, interviews: [ interview(status: "proposed", starts_at: "2026-12-15T10:00:00-08:00") ]))

      expect(opportunity.interviews.sole).to have_attributes(status: "proposed", starts_at: nil)
    end

    it "schedules the open Interview it matches once a time is firm" do
      proposed = opportunity.interviews.create!(kind: :technical, status: :proposed)

      apply(entry(match: opportunity.id, interviews: [
        interview(id: proposed.id, kind: "technical", starts_at: "2026-12-16T14:00:00Z")
      ]))

      expect(opportunity.interviews.sole).to eq(proposed)
      expect(proposed.reload).to have_attributes(status: "scheduled", starts_at: Time.utc(2026, 12, 16, 14))
    end

    it "moves the same Interview on a reschedule" do
      scheduled = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 16, 14))

      apply(entry(match: opportunity.id, interviews: [
        interview(id: scheduled.id, kind: "technical", starts_at: "2026-12-17T15:00:00Z")
      ]))

      expect(opportunity.interviews.sole).to eq(scheduled)
      expect(scheduled.reload.starts_at).to eq(Time.utc(2026, 12, 17, 15))
    end

    it "keeps the time a reschedule moved it from" do
      scheduled = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 16, 14))

      apply(entry(match: opportunity.id, interviews: [
        interview(id: scheduled.id, kind: "technical", starts_at: "2026-12-17T15:00:00Z")
      ]))

      expect(scheduled.reload.earlier_times).to eq([ Time.utc(2026, 12, 16, 14) ])
    end

    it "makes it proposed again when the Email says its time is off, keeping the old time as an earlier one" do
      scheduled = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 16, 14),
                                                 calendar_uid: "uid-1", calendar_sequence: 0)

      apply(entry(match: opportunity.id, interviews: [
        interview(id: scheduled.id, kind: "technical", status: "proposed", reschedule_needed: true)
      ]))

      expect(scheduled.reload).to have_attributes(status: "proposed", starts_at: nil, calendar_uid: "uid-1")
      expect(scheduled.earlier_times).to eq([ Time.utc(2026, 12, 16, 14) ])
    end

    it "doesn't let an Email older than the one that set the time move it, but keeps the time it names" do
      scheduled = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 16, 14),
                                                 time_read_at: Time.utc(2026, 12, 5))

      apply(entry(match: opportunity.id, interviews: [
        interview(id: scheduled.id, kind: "technical", starts_at: "2026-12-11T15:00:00Z")
      ]))
      apply(entry(match: opportunity.id, interviews: [
        interview(id: scheduled.id, kind: "technical", status: "proposed", reschedule_needed: true)
      ]), to: email(message_id: "<older@acme>"))

      expect(scheduled.reload).to have_attributes(status: "scheduled", starts_at: Time.utc(2026, 12, 16, 14))
      expect(scheduled.earlier_times).to eq([ Time.utc(2026, 12, 11, 15) ])
    end

    it "leaves a scheduled Interview's time alone when the Email gives none" do
      scheduled = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 16, 14))

      apply(entry(match: opportunity.id, interviews: [ interview(id: scheduled.id, kind: "technical", status: "proposed") ]))

      expect(scheduled.reload).to have_attributes(status: "scheduled", starts_at: Time.utc(2026, 12, 16, 14))
    end

    it "cancels the Interview it matches" do
      scheduled = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: Time.utc(2026, 12, 16, 14))

      apply(entry(match: opportunity.id, interviews: [ interview(id: scheduled.id, status: "cancelled") ]))

      expect(scheduled.reload).to have_attributes(status: "cancelled", starts_at: Time.utc(2026, 12, 16, 14))
    end

    it "adds the people it names, reusing the Participants it knows" do
      apply(entry(match: opportunity.id, participants: [ person("Jo Recruiter", "jo@acme.example") ],
                  interviews: [ interview(status: "proposed", people: [ "Jo Recruiter", "Sam Engineer" ]) ]))

      jo = Contact.for_address("jo@acme.example")
      sam = Contact.find_by!(name: "Sam Engineer")
      expect(opportunity.interviews.sole.contacts).to contain_exactly(jo, sam)
      expect(opportunity.participants.map { [ _1.contact, _1.part ] }).to contain_exactly([ jo, "recruiter" ], [ sam, "interviewer" ])
    end

    it "flags a low-confidence Interview" do
      apply(entry(match: opportunity.id, interviews: [ interview(status: "proposed", confidence: "low") ]))

      expect(Flag.sole).to have_attributes(record: opportunity.interviews.sole, reason: "low_confidence", change_kind: "created")
    end
  end

  describe "Interviews read from a calendar invite" do
    let(:opportunity) { Opportunity.start!(stage: :screening, company: acme) }

    def invite_email(**options)
      email(raw_source: mail_with_calendar_part(ics(**options)))
    end

    it "takes the invite's time, UID and people over the reading" do
      invited = invite_email

      apply(entry(match: opportunity.id, interviews: [ interview(starts_at: "2026-12-15T09:00:00-08:00", people: [ "Jo" ]) ]),
            to: invited)

      interview = opportunity.interviews.sole
      expect(interview).to have_attributes(status: "scheduled", starts_at: Time.utc(2026, 12, 15, 18), time_zone: "America/Los_Angeles",
                                           duration_minutes: 45, calendar_uid: "interview-1@acme.example", calendar_sequence: 0)
      sam = Contact.for_address("sam@acme.example")
      expect(interview.contacts).to eq([ sam ])
      expect(sam).to have_attributes(name: "Sam, Engineer", employer: acme)
      expect(opportunity.participants.sole).to have_attributes(contact: sam, part: "interviewer")
    end

    it "reads an invite the answer didn't mention" do
      apply(entry(match: opportunity.id), to: invite_email)

      expect(opportunity.interviews.sole).to have_attributes(kind: "other", status: "scheduled", calendar_uid: "interview-1@acme.example")
    end

    it "moves the Interview with that UID on a later SEQUENCE, even when the reading says new" do
      apply(entry(match: opportunity.id, interviews: [ interview ]), to: invite_email)
      later = invite_email(sequence: 1, dtstart: "DTSTART;TZID=America/Los_Angeles:20261216T130000",
                           dtend: "DTEND;TZID=America/Los_Angeles:20261216T140000")

      apply(entry(match: opportunity.id, interviews: [ interview ]), to: later)

      expect(opportunity.interviews.sole).to have_attributes(starts_at: Time.utc(2026, 12, 16, 21), duration_minutes: 60,
                                                             calendar_sequence: 1)
    end

    it "ignores an invite older than the one already read" do
      apply(entry(match: opportunity.id), to: invite_email(sequence: 2))
      stale = invite_email(sequence: 1, dtstart: "DTSTART;TZID=America/Los_Angeles:20261216T130000")

      apply(entry(match: opportunity.id), to: stale)

      expect(opportunity.interviews.sole).to have_attributes(starts_at: Time.utc(2026, 12, 15, 18), calendar_sequence: 2)
    end

    it "cancels the Interview on a cancelled invite, whatever the reading says" do
      apply(entry(match: opportunity.id), to: invite_email)
      scheduled = opportunity.interviews.sole

      apply(entry(match: opportunity.id, interviews: [ interview(id: scheduled.id, status: "scheduled") ]),
            to: email(raw_source: mail_with_calendar_part(ics(method: "CANCEL", sequence: 1), method: "CANCEL")))

      expect(scheduled.reload).to have_attributes(status: "cancelled", starts_at: Time.utc(2026, 12, 15, 18))
    end

    it "schedules a proposed Interview when its invite arrives" do
      proposed = opportunity.interviews.create!(kind: :phone_screen, status: :proposed)

      apply(entry(match: opportunity.id, interviews: [ interview(id: proposed.id) ]), to: invite_email)

      expect(opportunity.interviews.sole).to eq(proposed)
      expect(proposed.reload).to have_attributes(status: "scheduled", calendar_uid: "interview-1@acme.example")
    end
  end

  describe "Automatic merges and Merge suggestions" do
    let!(:existing) { Opportunity.start!(stage: :applied, company: acme, role_title: "Senior Software Engineer") }

    it "merges automatically two open Opportunities at one Company with the same Role title" do
      kept = apply(entry(role: { "title" => "Sr. Software Engineer" }, interviews: [ interview ])).sole

      expect(kept).to eq(existing)
      started = Opportunity.where.not(id: existing.id).sole
      expect(started.merged_into).to eq(existing)
      expect(existing.reload.emails).to include(source)
      expect(existing.interviews.size).to eq(1)
      expect(Flag.find_by(reason: "automatic_merge")).to have_attributes(email: source, opportunity: existing)
      expect(MergeSuggestion.count).to eq(0)
    end

    it "suggests a merge when two open Opportunities share a Company and have similar Role titles" do
      started = apply(entry(role: { "title" => "Software Engineer" })).sole

      expect(MergeSuggestion.sole).to have_attributes(records: [ existing, started ], reason: MergeSuggestion::REASONS[:similar_role],
                                                      state: "open", email: source)
      expect(started.reload.merged_into).to be_nil
    end

    it "suggests nothing for different Role titles" do
      apply(entry(role: { "title" => "Engineering Manager" }))

      expect(MergeSuggestion.count).to eq(0)
    end

    it "merges automatically an Opportunity with no Role title into the only other live one at its Company" do
      kept = apply(entry).sole

      expect(kept).to eq(existing)
      expect(Opportunity.where.not(id: existing.id).sole.merged_into).to eq(existing)
      expect(existing.reload.role_title).to eq("Senior Software Engineer")
      expect(Flag.find_by(reason: "automatic_merge")).to have_attributes(email: source, opportunity: existing)
    end

    it "doesn't merge an Opportunity with no Role title when its Company has several other live ones" do
      Opportunity.start!(stage: :applied, company: acme, role_title: "Data Engineer")

      apply(entry)

      expect(Opportunity.unmerged.count).to eq(3)
      expect(Merge.count).to eq(0)
    end

    it "suggests nothing between openings one Email names apart" do
      existing.update!(company: Company.create!(name: "Elsewhere"))

      apply(entry(role: { "title" => "Software Engineer" }), entry(role: { "title" => "Senior Software Engineer" }))

      expect(MergeSuggestion.count).to eq(0)
    end

    it "suggests nothing when either Opportunity has closed" do
      StageChanges.read_from_email(existing, :rejected, email: source)

      apply(entry(role: { "title" => "Senior Software Engineer" }))

      expect(MergeSuggestion.count).to eq(0)
      expect(Opportunity.unmerged.count).to eq(2)
    end

    it "merges automatically when an Email reveals a Company whose only live Opportunity has a similar title" do
      hunters = Agency.new(name: "Hunters").tap { _1.add_domain("hunters.example") }.tap(&:save!)
      undisclosed = Opportunity.start!(stage: :screening, agency: hunters, role_title: "Software Engineer")

      kept = apply(entry(match: undisclosed.id, agency: { "name" => "Hunters", "domain" => "hunters.example" })).sole

      expect(kept).to eq(undisclosed)
      expect(existing.reload.merged_into).to eq(undisclosed)
      expect(undisclosed.reload).to have_attributes(company: acme, agency: hunters)
      expect(MergeSuggestion.count).to eq(0)
    end

    it "suggests a merge when an Email reveals a Company that already has an open Opportunity" do
      hunters = Agency.new(name: "Hunters").tap { _1.add_domain("hunters.example") }.tap(&:save!)
      undisclosed = Opportunity.start!(stage: :screening, agency: hunters, role_title: "Platform Lead")

      apply(entry(match: undisclosed.id, agency: { "name" => "Hunters", "domain" => "hunters.example" }))

      expect(undisclosed.reload.company).to eq(acme)
      expect(MergeSuggestion.sole).to have_attributes(records: [ existing, undisclosed ], reason: MergeSuggestion::REASONS[:revealed_company])
    end

    it "never suggests the same pair twice, nor one the owner called not the same" do
      first = apply(entry(role: { "title" => "Software Engineer" })).sole
      MergeSuggestion.sole.not_the_same!

      apply(entry(match: first.id, role: { "title" => "Software Engineer" }), to: email)

      expect(MergeSuggestion.sole).to be_not_same
    end
  end

  it "applies an Email only once" do
    apply(entry)

    expect { apply(entry) }.not_to change(Opportunity, :count)
  end

  it "refuses an Extraction with no answer" do
    extraction = Extraction.create!(email: source, kind: :main, provider: "anthropic", model: "m",
                                    prompt_version: 1, input: "x", error: "timeout")

    expect { described_class.call(extraction) }.to raise_error(ArgumentError)
  end
end
