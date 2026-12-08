# Every rule for moving an Opportunity's Stage (release one spec, sections 7 and 11), in one place:
# what an Email may move it to, what the owner may, when its Quiet period runs out and it becomes
# Ghosted, and how it reopens. Opportunity only stores the Stage changes made here.
#
# - read_from_email: a Stage an Email names. Only forward, or to Rejected or Withdrawn; nothing
#   leaves a final Stage. A Ghosted Opportunity returns to the Stage it held before, or moves
#   forward of that one; any related Email reopens it, naming a Stage or not.
# - flag_read!: a Stage an Email gave is Flagged for the owner to check when it is an Offer or a
#   final Stage, or was read with low confidence.
# - by_hand!: the owner can move it anywhere, out of a final Stage too. Undoing a Flag is one.
# - sweep_quiet_periods!: every Opportunity whose Quiet period ran out by now becomes Ghosted,
#   dated when it ran out, with a Flag for the owner to confirm or undo. Moves made by a Backfill
#   are not Flagged: those whose Quiet period ran out on or before the moment the first Inbox to
#   finish its Backfill finished it, or while no Inbox has finished one; and, for each later
#   Backfill (an Inbox added later, or a Paused one resumed), those that ran out before it finished
#   on an Opportunity with mail it read. They come from old mail the owner already knows went
#   quiet. now must be no later than the oldest Email still waiting for extraction, as that Email
#   may restart a clock: EmailProcessing#tick sees to it. Safe to run any number of times.
module StageChanges
  # What reading a Stage from an Email did: moved (to a Stage it named), reopened (from Ghosted to
  # the Stage held before), unchanged (it named the Stage held, or none) or refused (the rules
  # don't allow the move it named). change is the Stage change made, if any.
  Read = Data.define(:outcome, :change) do
    def moved? = outcome == :moved
  end

  module_function

  # to: the Stage the Email names, or nil when it names none.
  def read_from_email(opportunity, to, email:, at: email.sent_at)
    to = to&.to_s
    opportunity.with_lock do
      if to && to != opportunity.stage && allowed_by_email?(opportunity, to)
        Read.new(outcome: :moved, change: opportunity.record_stage_change!(to, cause: :email, email:, at:))
      elsif opportunity.ghosted?
        change = opportunity.record_stage_change!(before_ghosted(opportunity), cause: :email, email:, at:)
        Read.new(outcome: :reopened, change:)
      else
        Read.new(outcome: to.nil? || to == opportunity.stage ? :unchanged : :refused, change: nil)
      end
    end
  end

  # change: a Stage change an Email made, moving an Opportunity or starting it.
  def flag_read!(change, low_confidence: false)
    flag!(change, :offer_or_final_stage) if Flag::FLAGGED_STAGES.include?(change.to_stage)
    flag!(change, :low_confidence) if low_confidence
  end

  # Returns the Stage change, or nil when the Opportunity already holds that Stage.
  def by_hand!(opportunity, to, at: Time.current)
    to = to.to_s
    opportunity.with_lock do
      raise Opportunity::StageNotAllowed, "#{to} is not a Stage" unless Stage::ALL.include?(to)
      next nil if to == opportunity.stage

      opportunity.record_stage_change!(to, cause: :by_hand, at:)
    end
  end

  # The Quiet period ran out.
  def ghost!(opportunity, at:)
    opportunity.with_lock do
      unless Stage::CAN_GO_QUIET.include?(opportunity.stage)
        raise Opportunity::StageNotAllowed, "an Opportunity at #{opportunity.stage} cannot become Ghosted"
      end

      opportunity.record_stage_change!(Stage::GHOSTED, cause: :quiet_period, at:)
    end
  end

  def sweep_quiet_periods!(now:, setting: Setting.current)
    first_backfill_finished_at = Inbox.minimum(:first_backfilled_at)
    inboxes = Inbox.all.to_a
    Opportunity.unmerged.where(stage: Stage::CAN_GO_QUIET).find_each do |opportunity|
      clock = QuietPeriod.new(opportunity, setting:)
      next unless clock.run_out?(now)

      ApplicationRecord.transaction do
        change = ghost!(opportunity, at: clock.runs_out_at)
        next if first_backfill_finished_at.nil? || change.changed_at <= first_backfill_finished_at
        next if moved_by_backfill?(opportunity, change, inboxes)

        flag!(change, :quiet_period)
      end
    end
  end

  # Whether the move came from another Inbox's Backfill: its Quiet period ran out before that
  # Backfill finished, or while it runs, and the Opportunity has mail that Backfill read.
  def moved_by_backfill?(opportunity, change, inboxes)
    inboxes.any? do |inbox|
      next false unless inbox.backfilled_at.nil? || change.changed_at <= inbox.backfilled_at

      opportunity.emails.where(inbox:).any? { inbox.backfilled_email?(_1) }
    end
  end

  # The Stage an Opportunity held when it last became Ghosted. Changes are read in the order they
  # were made, since a backfilled Email can carry an earlier date than the move to Ghosted.
  def before_ghosted(opportunity)
    return unless opportunity.ghosted?

    StageChange.where(opportunity:, to_stage: Stage::GHOSTED).order(:id).last&.from_stage
  end

  def allowed_by_email?(opportunity, to)
    base = opportunity.ghosted? ? before_ghosted(opportunity) : opportunity.stage
    to == base || Stage.forward?(base, to)
  end

  def flag!(change, reason)
    Flag.create!(record: change.opportunity, reason:, change_kind: :stage, field_name: "stage", email: change.email,
                 before_value: change.from_stage, after_value: change.to_stage)
  end
  private_class_method :allowed_by_email?, :flag!
end
