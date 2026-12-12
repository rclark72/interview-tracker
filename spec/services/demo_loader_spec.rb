require "rails_helper"

RSpec.describe DemoLoader do
  include ActiveSupport::Testing::TimeHelpers

  def load_demo(time_zone: "Eastern Time (US & Canada)")
    DemoLoader.call(time_zone:)
  end

  it "gives a believable pipeline: every Stage, upcoming and proposed Interviews, histories from Emails" do
    load_demo

    expect(Opportunity.distinct.pluck(:stage)).to match_array(Stage::ALL)
    expect(Interview.upcoming.where(starts_at: ..1.week.from_now)).to exist
    expect(Interview.proposed).to exist
    expect(Opportunity.where(company: nil)).to exist
    expect(Opportunity.unmerged).to all(satisfy { |opportunity| opportunity.emails.any? })
    expect(StageChange.email.count).to be > StageChange.where.not(cause: :email).count
    expect(StageChanges.before_ghosted(Opportunity.ghosted.sole)).to eq("screening")
  end

  it "uses real Companies at their real domains, and keeps everything else invented" do
    load_demo

    company_domains = Company.all.flat_map(&:domain_names)
    expect(company_domains).to include("spotify.com", "capitalone.com")
    expect(company_domains).to all(satisfy { !_1.end_with?(".example") })
    expect(Agency.all.flat_map(&:domain_names)).to all(end_with(".example"))
    Contact.where(employer_type: "Company").includes(:addresses, :employer).find_each do |contact|
      next if contact.addresses.empty?

      expect(contact.addresses.map { _1.address.split("@").last } & contact.employer.domain_names).to be_present
    end
    contact_addresses = ContactAddress.pluck(:address)
    Email.incoming.pluck(:from_address).uniq.each do |from|
      expect(from.end_with?(".example") || contact_addresses.include?(from)).to be(true), "#{from} is real and no Contact's"
    end
  end

  it "leaves Flags to check: one from an Email, a move to Ghosted and an Automatic merge" do
    load_demo

    expect(Flag.open.where.not(email: nil).where.not(reason: :automatic_merge)).to exist
    expect(Flag.open.quiet_period.sole).to have_attributes(record: Opportunity.ghosted.sole, after_value: "ghosted")

    merge = Flag.open.automatic_merge.select { _1.record.of_opportunities? }.sole
    kept = merge.record.kept
    expect(merge.record.other.merged_into).to eq(kept)
    expect { merge.undo! }.to change { Opportunity.unmerged.count }.by(1)
  end

  it "waits on the owner for an Automatic merge of two Companies and one of two Contacts on the Review list" do
    load_demo

    merges = ReviewList.new.flags.select { _1.change_kind == "merged" }.map(&:record)
    company_merge = merges.find { _1.kept.is_a?(Company) }
    contact_merge = merges.find { _1.kept.is_a?(Contact) }
    [ company_merge, contact_merge ].each do |merge|
      expect(merge).to have_attributes(automatic: true, state: "merged")
      expect(merge.other.merged_into).to eq(merge.kept)
    end
    expect { company_merge.undo! }.to change { Company.unmerged.count }.by(1)
    expect { contact_merge.undo! }.to change { Contact.unmerged.count }.by(1)
  end

  it "Flags every move an Email made to an Offer or a final Stage, as reading the Email does" do
    load_demo

    moves = StageChange.email.where(to_stage: Flag::FLAGGED_STAGES)
    expect(moves.count).to be > 1
    moves.each do |move|
      expect(Flag.open.offer_or_final_stage.where(record: move.opportunity, email: move.email)).to exist
    end
  end

  it "is already as the app's own rules leave it: sweeping Stages and Follow-ups again changes nothing" do
    travel_to(Time.utc(2027, 3, 10, 17, 30)) do
      load_demo

      expect {
        StageChanges.sweep_quiet_periods!(now: Time.current)
        FollowUpSweep.call
      }.not_to change { [ StageChange.count, Flag.count, FollowUp.count, FollowUp.open.count ] }
    end
  end

  it "waits on the owner for a Suggested change to a Locked field, one the Automatic merge left, and a Merge suggestion" do
    load_demo

    from_merge = SuggestedChange.open.where.not(merge_id: nil).sole
    expect(from_merge).to have_attributes(field_name: "role_title", proposed_value: "Sr. Backend Developer")
    change = SuggestedChange.open.where.not(email_id: nil).sole
    expect(change.record.locked_field?(change.field_name)).to be(true)
    expect(change.proposed_value).not_to eq(change.record[change.field_name])

    suggestion = MergeSuggestion.open.sole
    expect(AutomaticMerge.sure?(*suggestion.records, revealed: false)).to be(false)
  end

  it "has open Follow-ups of every kind, one of them overdue" do
    travel_to(Time.utc(2027, 3, 10, 17, 30)) { load_demo }

    open = FollowUp.open
    expect(open.distinct.pluck(:kind)).to match_array(FollowUp::KINDS.values)
    expect(open.where(due_on: ...Date.new(2027, 3, 10)).count).to eq(1)
  end

  it "keeps a handful of Filtered emails, headers only, from several senders" do
    load_demo

    expect(Email.filtered.count).to be_between(3, 8)
    expect(Email.filtered).to all(have_attributes(raw_source: nil, prefilter_rule: be_present))
    expect(FilteredSender.all.size).to be > 1
  end

  it "knows one Company only by name, revealed by an Agency" do
    load_demo

    revealed = Company.unmerged.where.missing(:domains).sole
    expect(revealed.opportunities.sole.agency).to be_present
  end

  it "stores the text of every incoming and sent Email" do
    load_demo

    emails = Email.where.not(processing_state: :filtered)
    expect(emails.sent).to exist
    expect(emails.map { EmailReading.new(_1).text }).to all(be_present)
  end

  it "stores no Company profiles and looks none up" do
    expect { load_demo }.not_to have_enqueued_job(LookUpCompanyProfileJob)

    expect(CompanyProfile.count).to eq(0)
  end

  it "is written to the tracker's author, Robert Clark, at his own address" do
    load_demo

    expect(Inbox.sole.address).to eq("rob@rclark.io")
    expect(Email.sent.pluck(:from_name)).to all(eq("Robert Clark"))
    expect(Email.incoming.where.not(raw_source: nil).map(&:raw_source)).to all(include("To: Robert Clark <rob@rclark.io>"))
  end

  it "reads from one made-up Fastmail Inbox that shows as connected" do
    load_demo

    expect(Inbox.sole).to have_attributes(provider: "fastmail", status: "connected", password_saved?: false,
                                             backfilled_at: be_present, first_backfilled_at: be_present)
    expect(Email.distinct.pluck(:inbox_id)).to eq([ Inbox.sole.id ])
  end

  it "dates everything from when it is loaded, in the owner's time zone" do
    loaded_at = Time.utc(2027, 3, 10, 17, 30)
    travel_to(loaded_at) { load_demo(time_zone: "Pacific Time (US & Canada)") }

    expect(Email.pluck(:sent_at)).to all(be_between(loaded_at - 60.days, loaded_at))
    expect(StageChange.pluck(:changed_at)).to all(be_between(loaded_at - 60.days, loaded_at))
    upcoming = Interview.scheduled.where(starts_at: loaded_at..)
    expect(upcoming.count).to be >= 3
    expect(upcoming.map(&:starts_at)).to all(be < loaded_at + 1.week)
    expect(upcoming.map { _1.starts_at.in_time_zone("Pacific Time (US & Canada)").hour }).to all(be_between(9, 17))
  end

  it "dates Interviews in a browser time zone Rails has no name for, leaving Settings alone" do
    travel_to(Time.utc(2027, 3, 10, 17, 30)) { load_demo(time_zone: "America/Boise") }

    expect(Interview.where.not(time_zone: nil).pluck(:time_zone).uniq).to eq([ "America/Boise" ])
    expect(Setting.current.time_zone).to eq(Setting.column_defaults["time_zone"])
  end

  it "gives every Contact on an Interview, and every hiring manager, a Contact profile in Apify's shape" do
    load_demo

    people = Interview.includes(:contacts).flat_map(&:contacts) | Participant.hiring_manager.map(&:contact)
    expect(people.size).to be > 4
    apify_keys = file_fixture("apify/a-full-profile.json").read.then { JSON.parse(_1).first.keys }
    people.each do |contact|
      profile = contact.profile
      expect(profile).to be_found, contact.name
      expect(profile).to have_attributes(name: contact.name, headline: be_present, current_title: be_present,
                                         looked_up_at: be_present, shows_facts?: true, works_elsewhere?: false)
      expect(profile.raw.keys).to match_array(apify_keys)
      expect(profile.past_experience).to be_present
    end
    expect(ContactProfile.count).to eq(people.size)
    expect(ContactProfile.all.map(&:contact)).to all(be_at_company)
    expect(ContactProfile.pluck(:linkedin_url)).to all(start_with("https://www.linkedin.com/in/demo-"))
  end

  # DemoLoader::ProfilesAndBriefs::PEOPLE is written for the people the rest of DemoLoader puts on
  # Interviews: a new demo Interview, or a new person on one, needs an entry there too.
  it "has a demo person for each Contact on an Interview and each hiring manager, with a brief for each kind of Interview they are on" do
    load_demo

    kinds = Participant.hiring_manager.includes(:contact).to_h { [ _1.contact.name, [] ] }
    InterviewContact.includes(:contact, :interview).each { (kinds[_1.contact.name] ||= []) << _1.interview.kind.to_sym }
    briefs = DemoLoader::ProfilesAndBriefs::PEOPLE.transform_values { _1[:briefs].keys }

    expect(briefs).to match(kinds.transform_values { contain_exactly(*_1.uniq) })
  end

  it "has an Interviewer brief written in advance for each person on each Interview, with common ground from an Owner profile" do
    Demo.start!(time_zone: "America/Chicago")

    owner = OwnerProfile.current
    expect(owner).to have_attributes(status: "found", name: "Robert Clark", shows_facts?: true)
    expect(owner.raw.keys).to match_array(ContactProfile.first.raw.keys)
    InterviewContact.includes(:interview, contact: :profile).find_each do |on|
      brief = on.contact.profile.brief_for(on.interview)
      expect(brief).to have_attributes(status: nil, model: Setting::STRONGER_MODELS[Setting.current.llm_provider], written_at: be_present,
                                       who_they_are: be_present, likely_to_probe: be_present, openers: be_present,
                                       without_owner_profile?: false), "#{on.contact.name}, #{on.interview.kind}"
    end
    expect(InterviewerBrief.all.map(&:common_ground)).to include(be_present)
  end

  it "looks no one up on LinkedIn or the web, and writes no brief, as the Demo loads it" do
    expect { Demo.start!(time_zone: "America/Chicago") }.not_to have_enqueued_job

    expect(InterviewerBrief.where.not(status: nil)).to be_empty

    expect(ContactProfile.where.not(web_findings_status: nil)).to be_empty
  end

  it "can be wiped with its history, as Reset demo and Set it up for real do" do
    load_demo

    expect { Opportunity.find_each(&:destroy!) }.to change(StageChange, :count).to(0)
      .and change(Flag.where(record_type: "Opportunity"), :count).to(0)
      .and change(FollowUp, :count).to(0)
      .and change(Interview, :count).to(0)
  end
end
