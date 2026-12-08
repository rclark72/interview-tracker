# The owner's candidacy for one Role at one Company. Its Stage only changes through the methods
# below, each of which records a Stage change with its cause.
class Opportunity < ApplicationRecord
  class StageNotAllowed < StandardError; end

  EMPLOYMENT_TYPES = { full_time: "full_time", contract: "contract", contract_to_hire: "contract_to_hire" }.freeze

  # The Role fields and the offer note: filled from Emails, and locked when the owner edits them.
  HAND_EDITABLE_FIELDS = %w[
    role_title role_level role_location role_remote role_employment_type role_compensation
    role_posting_url role_other_details offer_note
  ].freeze

  include LockableFields

  belongs_to :company, optional: true
  belongs_to :agency, optional: true
  belongs_to :merged_into, class_name: "Opportunity", optional: true

  has_many :stage_changes, -> { in_order }, dependent: :destroy
  has_many :participants, dependent: :destroy
  has_many :contacts, -> { distinct }, through: :participants
  has_many :interviews, dependent: :destroy
  has_many :follow_ups, dependent: :destroy
  has_many :opportunity_emails, dependent: :destroy
  has_many :emails, through: :opportunity_emails
  has_many :flags, as: :record, dependent: :destroy
  has_many :merge_suggestions, dependent: :destroy
  has_many :merge_suggestions_as_other, class_name: "MergeSuggestion", foreign_key: :other_opportunity_id,
                                        inverse_of: :other_opportunity, dependent: :destroy
  # The sent-mail calls made about it.
  has_many :extractions, dependent: :nullify

  # Scopes only (Opportunity.applied); the Stage is never set through enum bang methods.
  enum :stage, Stage::ALL.index_with(&:itself), instance_methods: false, validate: true
  enum :role_employment_type, EMPLOYMENT_TYPES, prefix: :role, validate: { allow_nil: true }

  scope :open_stage, -> { where(stage: Stage::OPEN) }
  scope :unmerged, -> { where(merged_into_id: nil) }

  validate :stage_set_through_rules, on: :update
  validate :not_merged_into_itself

  # Starts an Opportunity at a Stage and records how it started.
  def self.start!(stage: "prospect", cause: :by_hand, email: nil, at: Time.current, **attributes)
    raise StageNotAllowed, "an Opportunity cannot start Ghosted" if stage.to_s == Stage::GHOSTED

    transaction do
      create!(attributes.merge(stage: stage.to_s)).tap do |opportunity|
        opportunity.stage_changes.create!(from_stage: nil, to_stage: stage.to_s, cause:, email:, changed_at: at)
      end
    end
  end

  def final?
    Stage.final?(stage)
  end

  def open?
    Stage.open?(stage)
  end

  def ghosted?
    stage == Stage::GHOSTED
  end

  # A move read from an Email. Only forward, or to Rejected or Withdrawn; nothing leaves a final
  # Stage. From Ghosted it returns to the Stage held before, or moves forward of that one.
  # Returns the Stage change, or nil when the Email names the Stage already held.
  def move_by_email!(to, email:, at: email.sent_at)
    to = to.to_s
    with_lock do
      return nil if to == stage

      base = ghosted? ? stage_before_ghosted : stage
      unless to == base || Stage.forward?(base, to)
        raise StageNotAllowed, "an Email cannot move an Opportunity from #{stage} to #{to}"
      end

      record_stage_change!(to, cause: :email, email:, at:)
    end
  end

  # A new related Email on a Ghosted Opportunity returns it to the Stage it had before.
  def reopen_from_ghosted!(email:, at: email.sent_at)
    with_lock do
      raise StageNotAllowed, "only a Ghosted Opportunity reopens" unless ghosted?

      record_stage_change!(stage_before_ghosted, cause: :email, email:, at:)
    end
  end

  # The Quiet period ran out.
  def ghost!(at: Time.current)
    with_lock do
      unless Stage::CAN_GO_QUIET.include?(stage)
        raise StageNotAllowed, "an Opportunity at #{stage} cannot become Ghosted"
      end

      record_stage_change!(Stage::GHOSTED, cause: :quiet_period, at:)
    end
  end

  # The owner can move an Opportunity anywhere, including out of a final Stage.
  def change_stage_by_hand!(to, at: Time.current)
    to = to.to_s
    with_lock do
      raise StageNotAllowed, "#{to} is not a Stage" unless Stage::ALL.include?(to)
      return nil if to == stage

      record_stage_change!(to, cause: :by_hand, at:)
    end
  end

  # The Stage an Opportunity held when it last became Ghosted. Changes are read in the order
  # they were made, since a backfilled Email can carry an earlier date than the move to Ghosted.
  def stage_before_ghosted
    return unless ghosted?

    StageChange.where(opportunity: self, to_stage: Stage::GHOSTED).order(:id).last&.from_stage
  end

  # The Opportunity a hand merge kept, following the chain of merges, or itself when not merged.
  def kept_opportunity
    seen = []
    opportunity = self
    while opportunity.merged_into && !seen.include?(opportunity.id)
      seen << opportunity.id
      opportunity = opportunity.merged_into
    end
    opportunity
  end

  def company_name
    company&.name
  end

  # The owner names the Company of an Opportunity whose Company is still unknown: an existing
  # Company with that name (case aside) is used, otherwise a new one is made.
  def name_company_by_hand!(name)
    name = name.to_s.squish
    raise ArgumentError, "Give the Company a name." if name.empty?

    transaction do
      self.company = Company.named(name) || Company.create!(name:)
      save!
    end
    company
  end

  # What the owner calls it: the Company, or the Agency while the Company is still unknown.
  def display_name
    company_name || agency&.name || "Unknown company"
  end

  # The soonest scheduled Interview still ahead. Reads loaded Interviews when they are loaded.
  def next_interview
    now = Time.current
    interviews.select { _1.scheduled? && _1.starts_at >= now }.min_by(&:starts_at)
  end

  # Its open Deadline Follow-ups, soonest first.
  def open_deadlines
    follow_ups.open.deadline.order(:due_on, :id)
  end

  # Interviews with a time first, in time order, then proposed ones in the order they came.
  def interviews_in_order
    interviews.sort_by { [ _1.starts_at ? 0 : 1, _1.starts_at || _1.created_at, _1.id ] }
  end

  private

  def record_stage_change!(to, cause:, at:, email: nil)
    change = stage_changes.create!(from_stage: stage, to_stage: to, cause:, email:, changed_at: at)
    @setting_stage = true
    update!(stage: to)
    stage_changes.reset
    close_follow_ups!(email:, at:) if Stage.final?(to)
    change
  ensure
    @setting_stage = false
  end

  # Every open Follow-up closes when the Opportunity reaches a final Stage.
  def close_follow_ups!(email:, at:)
    follow_ups.open.each { _1.close!(:not_needed, reason: :final_stage, email:, at:) }
  end

  def stage_set_through_rules
    return unless will_save_change_to_stage? && !@setting_stage

    errors.add(:stage, "changes only through a Stage change")
  end

  def not_merged_into_itself
    errors.add(:merged_into, "cannot be the same Opportunity") if merged_into_id && merged_into_id == id
  end
end
