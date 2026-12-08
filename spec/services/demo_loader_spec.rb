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

    merge = Flag.open.automatic_merge.sole
    kept = merge.record.kept_opportunity
    expect(merge.record.other_opportunity.merged_into).to eq(kept)
    expect { merge.undo! }.to change { Opportunity.unmerged.count }.by(1)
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

  it "waits on the owner for a Suggested change to a Locked field and a Merge suggestion" do
    load_demo

    change = SuggestedChange.open.sole
    expect(change.record.locked_field?(change.field_name)).to be(true)
    expect(change.proposed_value).not_to eq(change.record[change.field_name])

    suggestion = MergeSuggestion.open.sole
    expect(AutomaticMerge.sure?(*suggestion.opportunities, revealed: false)).to be(false)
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

    revealed = Company.where.missing(:domains).sole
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

    expect(Setting.current.time_zone).to eq("Pacific Time (US & Canada)")
    expect(Email.pluck(:sent_at)).to all(be_between(loaded_at - 60.days, loaded_at))
    expect(StageChange.pluck(:changed_at)).to all(be_between(loaded_at - 60.days, loaded_at))
    upcoming = Interview.scheduled.where(starts_at: loaded_at..)
    expect(upcoming.count).to be >= 3
    expect(upcoming.map(&:starts_at)).to all(be < loaded_at + 1.week)
    expect(upcoming.map { _1.starts_at.in_time_zone("Pacific Time (US & Canada)").hour }).to all(be_between(9, 17))
  end

  it "takes the browser's time zone as well as a Settings one" do
    load_demo(time_zone: "America/Chicago")

    expect(Setting.current.time_zone).to eq("Central Time (US & Canada)")
  end

  it "takes a browser time zone Rails has no name for, keeping one with the same clock" do
    travel_to(Time.utc(2027, 3, 10, 17, 30)) { load_demo(time_zone: "America/Boise") }

    expect(Setting.current.time_zone).to eq("Mountain Time (US & Canada)")
    expect(Interview.where.not(time_zone: nil).pluck(:time_zone).uniq).to eq([ "America/Boise" ])
  end

  it "can be wiped with its history, as Reset demo and Set it up for real do" do
    load_demo

    expect { Opportunity.find_each(&:destroy!) }.to change(StageChange, :count).to(0)
      .and change(Flag.where(record_type: "Opportunity"), :count).to(0)
      .and change(FollowUp, :count).to(0)
      .and change(Interview, :count).to(0)
  end
end
