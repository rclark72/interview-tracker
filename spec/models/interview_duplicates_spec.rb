require "rails_helper"

RSpec.describe InterviewDuplicates do
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Providi")) }
  let(:uid) { "040000008200E00074C5B7101A82E008" }
  let(:wednesday) { Time.utc(2026, 12, 9, 21) }
  let(:friday) { Time.utc(2026, 12, 11, 20) }

  def interview(**attributes)
    opportunity.interviews.create!(kind: :technical, status: :scheduled, duration_minutes: 60, **attributes)
  end

  it "keeps the latest invite of a rescheduled Interview, and folds a copy without an invite into it" do
    notice = interview(starts_at: wednesday, time_zone: "America/New_York")
    first_invite = interview(starts_at: wednesday, time_zone: "America/Denver", calendar_uid: uid, calendar_sequence: 1)
    reschedule = interview(starts_at: friday, time_zone: "America/Denver", calendar_uid: uid, calendar_sequence: 2)

    folded = described_class.collapse!(opportunity)

    expect(folded).to contain_exactly(notice, first_invite)
    expect(opportunity.interviews.reload).to eq([ reschedule ])
    expect(reschedule.reload.starts_at).to eq(friday)
  end

  it "moves the folded Interview's Contacts, Flags and notes, and drops its duplicate Prep" do
    caleb = Contact.create!(name: "Caleb Anthony")
    kept = interview(starts_at: friday, calendar_uid: uid, calendar_sequence: 2)
    other = interview(starts_at: wednesday, calendar_uid: uid, calendar_sequence: 1, notes: "Systems design")
    other.interview_contacts.create!(contact: caleb)
    flag = Flag.create!(record: other, change_kind: "created", reason: "low_confidence",
                         email: Email.create!(email_attributes))
    kept_prep = opportunity.follow_ups.create!(kind: :prep, source: :interview, interview: kept, what: "Prepare")
    opportunity.follow_ups.create!(kind: :prep, source: :interview, interview: other, what: "Prepare")

    described_class.collapse!(opportunity)

    kept.reload
    expect(kept.contacts).to eq([ caleb ])
    expect(kept.notes).to eq("Systems design")
    expect(flag.reload.record).to eq(kept)
    expect(opportunity.follow_ups.prep).to eq([ kept_prep ])
  end

  it "leaves different Interviews alone" do
    screen = interview(kind: :phone_screen, starts_at: wednesday)
    technical = interview(starts_at: wednesday)
    other_invite = interview(starts_at: friday, calendar_uid: "other", calendar_sequence: 0)
    same_time_other_invite = interview(starts_at: friday, calendar_uid: uid, calendar_sequence: 0)
    proposed = opportunity.interviews.create!(kind: :technical, status: :proposed)

    expect(described_class.collapse!(opportunity)).to be_empty
    expect(opportunity.interviews.reload)
      .to contain_exactly(screen, technical, other_invite, same_time_other_invite, proposed)
  end

  it "runs when a hand merge brings the copies together" do
    other = Opportunity.start!(stage: "interviewing", company: opportunity.company)
    interview(starts_at: friday, calendar_uid: uid, calendar_sequence: 2)
    other.interviews.create!(kind: :technical, status: :scheduled, starts_at: wednesday, calendar_uid: uid, calendar_sequence: 1)

    HandMerge.new(opportunity, other).merge!

    expect(opportunity.reload.interviews.map(&:starts_at)).to eq([ friday ])
  end
end

RSpec.describe InterviewDuplicates, "with a reading that couldn't tell the kind" do
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Brightway")) }
  let(:friday) { Time.utc(2026, 11, 20, 18) }

  it "folds an Interview of kind other into the one at the same time, and takes the kind" do
    invite = opportunity.interviews.create!(kind: :other, status: :scheduled, starts_at: friday, calendar_uid: "a", calendar_sequence: 1)
    from_text = opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: friday)

    expect(described_class.collapse!(opportunity)).to eq([ from_text ])
    expect(invite.reload.kind).to eq("technical")
  end

  it "leaves an Interview of kind other alone beside two other kinds at that time" do
    opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: friday)
    opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: friday)
    opportunity.interviews.create!(kind: :other, status: :scheduled, starts_at: friday)

    expect(described_class.collapse!(opportunity)).to be_empty
  end
end

# EquipmentShare: the invite was read first and had already moved the screen, then LinkedIn
# messages about the old time and the reschedule came in on Opportunities merged in later.
RSpec.describe InterviewDuplicates, "with a rescheduled Interview" do
  let(:opportunity) { Opportunity.start!(stage: "screening", company: Company.create!(name: "EquipmentShare")) }
  let(:teddy) { Contact.create!(name: "Theodore Picciocca") }
  let(:friday) { Time.utc(2026, 12, 4, 18) }
  let(:tuesday) { Time.utc(2026, 12, 8, 18) }
  let!(:screen) do
    opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: friday,
                                   calendar_uid: "uid@google.com", calendar_sequence: 0).tap do
      _1.update!(starts_at: tuesday, calendar_sequence: 2)
      _1.interview_contacts.create!(contact: teddy)
    end
  end

  def proposed(kind: :other, contact: teddy)
    opportunity.interviews.create!(kind:, status: :proposed).tap { _1.interview_contacts.create!(contact:) if contact }
  end

  it "folds one at a time the Interview was moved from" do
    old_time = opportunity.interviews.create!(kind: :other, status: :done, starts_at: friday)

    expect(described_class.collapse!(opportunity)).to eq([ old_time ])
    expect(opportunity.interviews.reload).to eq([ screen ])
    expect(screen.reload).to have_attributes(status: "scheduled", starts_at: tuesday)
  end

  it "folds a proposed one that shares a person into the only scheduled one, and flags it" do
    reschedule = proposed(kind: :phone_screen)
    confirmation = proposed

    expect(described_class.collapse!(opportunity)).to contain_exactly(reschedule, confirmation)
    expect(opportunity.interviews.reload).to eq([ screen ])
    expect(Flag.open.folded.map(&:record)).to eq([ screen, screen ])
  end

  it "leaves a proposed one alone when it shares nobody, or is another kind" do
    nobody = proposed(contact: nil)
    technical = proposed(kind: :technical)

    expect(described_class.collapse!(opportunity)).to be_empty
    expect(opportunity.interviews.reload).to contain_exactly(screen, nobody, technical)
  end

  it "leaves a proposed one alone when two Interviews could be it" do
    opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: Time.utc(2026, 12, 20, 18))
                .interview_contacts.create!(contact: teddy)
    reschedule = proposed

    expect(described_class.collapse!(opportunity)).to be_empty
    expect(opportunity.interviews.reload).to include(reschedule)
  end

  it "splits them apart again when the Flag is undone, and doesn't fold them again" do
    notes = proposed.tap { _1.update!(notes: "Bring questions") }
    sam = Contact.create!(name: "Sam Hiring")
    notes.interview_contacts.create!(contact: sam)
    described_class.collapse!(opportunity)

    Flag.folded.sole.undo!

    back = opportunity.interviews.reload.find(notes.id)
    expect(back).to have_attributes(status: "proposed", notes: "Bring questions")
    expect(back.contacts).to contain_exactly(teddy, sam)
    expect(screen.reload.contacts).to eq([ teddy ])
    expect(screen.notes).to be_nil
    expect(described_class.collapse!(opportunity)).to be_empty
  end
end
