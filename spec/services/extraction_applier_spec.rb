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
            agency: { "name" => nil, "domain" => nil }, role: {}, stage_change: nil)
    {
      "match" => { "id" => match.to_s, "confidence" => confidence },
      "company" => company, "agency" => agency,
      "role" => ExtractionApplier::ROLE_FIELDS.keys.index_with(nil).merge(role),
      "stage_change" => stage_change, "participants" => [], "interviews" => [], "follow_ups" => [],
      "completed_follow_ups" => []
    }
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

    it "fills empty fields on a final Opportunity too" do
      opportunity.move_by_email!(:rejected, email: email)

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
      sure = Opportunity.start!(stage: :applied, company: acme)
      unsure = Opportunity.start!(stage: :applied, company: acme)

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

  describe "Stages" do
    it "moves forward, skipping Stages when the Email says so" do
      opportunity = Opportunity.start!(stage: :applied, company: acme)

      apply(entry(match: opportunity.id, stage_change: stage_change("interviewing")))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.reorder(:id).last).to have_attributes(from_stage: "applied", to_stage: "interviewing",
                                                                cause: "email", email: source)
    end

    it "never moves backward" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)

      apply(entry(match: opportunity.id, stage_change: stage_change("screening")))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.count).to eq(1)
      expect(source.reload.opportunities).to eq([ opportunity ])
    end

    it "never leaves Rejected or Withdrawn" do
      rejected = Opportunity.start!(stage: :rejected, company: acme)
      withdrawn = Opportunity.start!(stage: :withdrawn, company: acme)

      apply(entry(match: rejected.id, stage_change: stage_change("interviewing")))
      apply(entry(match: withdrawn.id, stage_change: stage_change("offer")), to: email)

      expect([ rejected.reload.stage, withdrawn.reload.stage ]).to eq(%w[rejected withdrawn])
    end

    it "returns a Ghosted Opportunity to the Stage it had before on a new related Email" do
      opportunity = Opportunity.start!(stage: :screening, company: acme)
      opportunity.ghost!

      apply(entry(match: opportunity.id))

      expect(opportunity.reload.stage).to eq("screening")
      expect(opportunity.stage_changes.reorder(:id).last).to have_attributes(from_stage: "ghosted", to_stage: "screening", email: source)
    end

    it "moves a Ghosted Opportunity straight on when the Email names a later Stage" do
      opportunity = Opportunity.start!(stage: :screening, company: acme)
      opportunity.ghost!

      apply(entry(match: opportunity.id, stage_change: stage_change("interviewing")))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.reorder(:id).last).to have_attributes(from_stage: "ghosted", to_stage: "interviewing")
    end

    it "returns a Ghosted Opportunity to its Stage when the Email names an earlier one" do
      opportunity = Opportunity.start!(stage: :interviewing, company: acme)
      opportunity.ghost!

      apply(entry(match: opportunity.id, stage_change: stage_change("applied")))

      expect(opportunity.reload.stage).to eq("interviewing")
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
