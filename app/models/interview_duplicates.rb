# Folds together the Interviews of one Opportunity that are the same conversation. Duplicates
# come from Emails about one Interview that were read before their Opportunities were known to be
# the same: each made its own Interview, and a hand merge then brought them together.
#
# Two Interviews are the same when:
# - they carry the same calendar invite UID. The one with the latest SEQUENCE wins, since it holds
#   the latest reschedule or cancellation.
# - one has no invite UID and both are of the same kind and start at the same time. The one with
#   an invite wins, else the older one.
#
# The kept Interview takes the other's Contacts, Flags and notes. The other's Prep or Thank-you
# goes when the kept one has its own of that kind, and moves to it otherwise.
class InterviewDuplicates
  def self.collapse!(opportunity)
    new(opportunity).collapse!
  end

  def initialize(opportunity)
    @opportunity = opportunity
  end

  # Returns the Interviews folded away.
  def collapse!
    folded = []
    ApplicationRecord.transaction do
      folded += fold_same_time
      folded += fold_same_invite
    end
    @opportunity.interviews.reset
    folded
  end

  private

  def interviews
    @opportunity.interviews.reload.includes(:interview_contacts, :follow_ups).order(:id).to_a
  end

  def fold_same_time
    timed = interviews.select { _1.starts_at && !_1.cancelled? }
    timed.group_by { [ _1.kind, _1.starts_at ] }.values.flat_map do |group|
      without_invite = group.reject { _1.calendar_uid.present? }
      next [] if without_invite.empty? || group.size < 2

      keeper = group.find { _1.calendar_uid.present? } || group.first
      (without_invite - [ keeper ]).each { fold(_1, into: keeper) }
    end
  end

  def fold_same_invite
    interviews.select { _1.calendar_uid.present? }.group_by(&:calendar_uid).values.flat_map do |group|
      next [] if group.size < 2

      keeper = group.max_by { [ _1.calendar_sequence || -1, -_1.id ] }
      (group - [ keeper ]).each { fold(_1, into: keeper) }
    end
  end

  def fold(other, into:)
    keeper = into
    (other.contacts - keeper.contacts).each { keeper.interview_contacts.create!(contact: _1) }
    other.flags.update_all(record_id: keeper.id)
    other.follow_ups.each do |follow_up|
      if follow_up.from_interview? && keeper.follow_ups.reload.exists?(kind: follow_up.kind)
        follow_up.destroy!
      else
        follow_up.update!(interview: keeper)
      end
    end
    notes = [ keeper.notes, other.notes ].compact_blank.uniq.join("\n\n").presence
    keeper.update!(notes:) if notes != keeper.notes
    other.reload.destroy!
    other
  end
end
