# Folds together the Interviews of one Opportunity that are the same conversation. Duplicates
# come from Emails about one Interview that were read before their Opportunities were known to be
# the same: each made its own Interview, and a merge then brought them together. Mail read out of
# order, from several Inboxes, does the same.
#
# Two Interviews are the same when:
# - they carry the same calendar invite UID. The one with the latest SEQUENCE wins, since it holds
#   the latest reschedule or cancellation.
# - one has no invite UID and its time is the other's time, now or before (a time it was moved
#   from), and they are of the same kind or one is of kind "other" (what a reading that can't tell
#   the kind gives). The one with an invite wins, else the one that was moved, else the older one,
#   and it takes the other's kind if its own is "other".
# - one is proposed, with no invite, and there is exactly one scheduled or invite-backed open
#   Interview of a matching kind that shares a Contact with it. That fold leaves a Flag, since it
#   is a guess; undoing the Flag splits the two apart again, and they are never folded again.
#
# Each fold can be undone: InterviewDuplicates.split! undoes one from its Flag, and unfold! undoes
# every fold a collapse! made (folds), for a Merge of two Opportunities that is undone
# (Merge::Journal::Opportunities), so the folded Interviews come back as they were.
#
# The kept Interview takes the other's Contacts, Flags, notes and times. The other's Prep or
# Thank-you goes when the kept one has its own of that kind, and moves to it otherwise. Interviewer
# briefs go the same way (contact profiles spec, section 8): the kept Interview keeps its own brief
# for each Contact, and takes the other's only where it has none from that Contact profile.
class InterviewDuplicates
  def self.collapse!(opportunity)
    new(opportunity).collapse!
  end

  # Undoes the folds a collapse! made (folds, as it gave them), the last first. One whose Flag the
  # owner has undone since is split already. One whose kept Interview has gone since is left. The
  # Flag of a fold undone here goes with it: the two weren't split by the owner, so nothing keeps
  # them from being folded again (split_before?).
  def self.unfold!(folds)
    folds.reverse_each do |fold|
      flag = Flag.find_by(id: fold["flag_id"]) if fold["flag_id"]
      next if flag&.undone?

      keeper = Interview.find_by(id: fold["keeper_id"])
      next unless keeper

      split!(keeper, fold["journal"])
      flag&.destroy!
    end
  end

  # What each fold of the last collapse! took, to undo them all (unfold!): the kept Interview's id,
  # the fold's journal and, for a fold on a guess, its Flag's id.
  attr_reader :folds

  def initialize(opportunity)
    @opportunity = opportunity
    @folds = []
  end

  # Returns the Interviews folded away.
  def collapse!
    folded = []
    ApplicationRecord.transaction do
      folded += fold_same_time
      folded += fold_same_invite
      folded += fold_earlier_time
      folded += fold_proposed
    end
    @opportunity.interviews.reset
    folded
  end

  # Folds other into keeper and returns what it takes to split them apart again. It must run
  # inside a transaction: the briefs move before the Contacts do, and the InterviewContact callback
  # that writes a brief for a Contact put on keeper runs at commit, when it finds the brief already
  # there (InterviewerBriefs.put_on). Outside one, each Contact's callback would run before the
  # rest of the fold.
  def fold!(other, into:)
    keeper = into
    journal = {
      "interview" => other.attributes.except("updated_at"),
      "contact_ids" => other.contacts.ids,
      "added_contact_ids" => (other.contacts - keeper.contacts).map(&:id),
      "flag_ids" => other.flags.ids,
      "follow_up_ids" => [],
      "brief_ids" => other.interviewer_briefs.where.not(contact_profile_id: keeper.interviewer_briefs.select(:contact_profile_id)).ids,
      "keeper" => keeper.attributes.slice("kind", "notes", "earlier_starts_at")
    }
    InterviewerBrief.where(id: journal["brief_ids"]).update_all(interview_id: keeper.id)
    journal["added_contact_ids"].each { keeper.interview_contacts.create!(contact_id: _1) }
    other.flags.update_all(record_id: keeper.id)
    other.follow_ups.each do |follow_up|
      if follow_up.from_interview? && keeper.follow_ups.reload.exists?(kind: follow_up.kind)
        follow_up.destroy!
      else
        follow_up.update!(interview: keeper)
        journal["follow_up_ids"] << follow_up.id
      end
    end
    keeper.kind = other.kind if keeper.other?
    keeper.notes = [ keeper.notes, other.notes ].compact_blank.uniq.join("\n\n").presence
    ([ other.starts_at ] + other.earlier_times).each { keeper.add_earlier_time(_1) }
    keeper.save! if keeper.changed?
    other.reload.destroy!
    @folds << { "keeper_id" => keeper.id, "journal" => journal }
    journal
  end

  # Undoes a fold!: the folded Interview comes back, with its own id, Contacts, Flags and
  # Follow-ups, and the kept one loses what it took, where it hasn't changed since. A brief it took
  # for a Contact it loses goes back too, and the Interview that splits off gets a fresh brief for
  # each of its Contacts if it is still proposed or scheduled (contact profiles spec, section 8).
  def self.split!(keeper, journal)
    ApplicationRecord.transaction do
      other = keeper.opportunity.interviews.create!(journal["interview"])
      journal["contact_ids"].each { other.interview_contacts.create!(contact_id: _1) }
      keeper.interview_contacts.where(contact_id: journal["added_contact_ids"]).destroy_all
      Flag.where(id: journal["flag_ids"]).update_all(record_id: other.id)
      FollowUp.where(id: journal["follow_up_ids"], interview_id: keeper.id).update_all(interview_id: other.id)
      back = InterviewerBrief.where(id: journal["brief_ids"], interview_id: keeper.id)
                             .where(contact_profile: ContactProfile.where(contact_id: journal["added_contact_ids"])).ids
      InterviewerBrief.where(id: back).update_all(interview_id: other.id)
      keeper.update!(journal["keeper"])
      # A brief that came back is written afresh here; each Contact with none there gets theirs from
      # being put on it (InterviewerBriefs.put_on, which leaves one being written alone), so each
      # brief is queued once.
      InterviewerBrief.where(id: back).includes(:contact_profile).each { InterviewerBriefs.write_later(_1.contact_profile, on: other) }
      other
    end
  end

  private

  def interviews
    @opportunity.interviews.reload.includes(:interview_contacts, :follow_ups).order(:id).to_a
  end

  def fold_same_time
    timed = interviews.select { _1.starts_at && !_1.cancelled? }
    timed.group_by(&:starts_at).values.flat_map do |at_once|
      kinds = at_once.map(&:kind).uniq - [ "other" ]
      # "other" ones join the one kind there is; beside several kinds they are left alone.
      next fold_group(at_once) if kinds.size <= 1

      kinds.flat_map { |kind| fold_group(at_once.select { _1.kind == kind }) }
    end
  end

  def fold_group(group)
    without_invite = group.reject { _1.calendar_uid.present? }
    return [] if without_invite.empty? || group.size < 2

    keeper = group.find { _1.calendar_uid.present? } || group.min_by(&:id)
    folding = without_invite - [ keeper ]
    folding.each { fold!(_1, into: keeper) }
    folding
  end

  def fold_same_invite
    interviews.select { _1.calendar_uid.present? }.group_by(&:calendar_uid).values.flat_map do |group|
      next [] if group.size < 2

      keeper = group.max_by { [ _1.calendar_sequence || -1, -_1.id ] }
      (group - [ keeper ]).each { fold!(_1, into: keeper) }
    end
  end

  # One without an invite at a time another was moved from.
  def fold_earlier_time
    folded = []
    loop do
      live = interviews.reject(&:cancelled?)
      pair = live.lazy.filter_map do |other|
        next if other.calendar_uid.present? || other.starts_at.nil?

        keeper = live.find { _1 != other && same_kind?(_1, other) && _1.earlier_times.include?(other.starts_at) }
        [ other, keeper ] if keeper
      end.first
      break folded unless pair

      fold!(pair[0], into: pair[1])
      folded << pair[0]
    end
  end

  def fold_proposed
    live = interviews.reject(&:cancelled?)
    firm = live.select { (_1.scheduled? || _1.calendar_uid.present?) && !_1.done? }
    live.select { _1.proposed? && _1.calendar_uid.blank? }.filter_map do |other|
      keepers = firm.select { same_kind?(_1, other) && (_1.contacts & other.contacts).any? && !split_before?(_1, other) }
      next unless keepers.one?

      keeper = keepers.first
      journal = fold!(other, into: keeper.reload)
      flag = Flag.create!(record: keeper, change_kind: :folded, reason: :same_interview,
                          before_value: journal.to_json, after_value: other.id.to_s)
      @folds.last["flag_id"] = flag.id
      other
    end
  end

  def same_kind?(one, other)
    one.kind == other.kind || one.other? || other.other?
  end

  # The owner undid a fold of these two before.
  def split_before?(keeper, other)
    Flag.undone.folded.exists?(record: keeper, after_value: other.id.to_s)
  end
end
