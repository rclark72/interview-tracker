# The owner's candidacy for one Role at one Company. Its Stage only changes through StageChanges,
# which holds the rules and records each Stage change here with its cause.
class Opportunity < ApplicationRecord
  class StageNotAllowed < StandardError; end

  # The reason a removed Opportunity's Emails keep as Lookalikes.
  NOT_A_JOB = "Removed by hand: not a job opportunity."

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
  # The Opportunities merged into it go with it.
  has_many :merged_away, class_name: "Opportunity", foreign_key: :merged_into_id, inverse_of: :merged_into,
                         dependent: :destroy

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
  # Automatic merges it kept, or was merged away by; they stay with it through a hand merge.
  has_many :automatic_merges_kept, class_name: "AutomaticMerge", foreign_key: :kept_opportunity_id,
                                   inverse_of: :kept_opportunity, dependent: :destroy
  has_many :automatic_merges_away, class_name: "AutomaticMerge", foreign_key: :other_opportunity_id,
                                   inverse_of: :other_opportunity, dependent: :destroy
  # The sent-mail calls made about it.
  has_many :extractions, dependent: :nullify

  # Scopes only (Opportunity.applied); the Stage is never set through enum bang methods.
  enum :stage, Stage::ALL.index_with(&:itself), instance_methods: false, validate: true
  enum :role_employment_type, EMPLOYMENT_TYPES, prefix: :role, validate: { allow_nil: true }

  scope :open_stage, -> { where(stage: Stage::OPEN) }
  scope :unmerged, -> { where(merged_into_id: nil) }

  validate :stage_set_through_rules, on: :update

  # Reaching Interviewing makes everyone taking part in it due a search for Possible matches
  # (contact profiles spec, section 4).
  after_update_commit :search_people, if: -> { saved_change_to_stage?(to: "interviewing") }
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

  # What is known of the Role, as lines of text, for an Interviewer brief (contact profiles spec,
  # section 7); nil while nothing is.
  def role_facts
    {
      "Company" => company_name, "Title" => role_title, "Level" => role_level, "Location" => role_location,
      "Remote" => role_remote, "Details" => role_other_details
    }.compact_blank.map { "#{_1}: #{_2}" }.join("\n").presence
  end

  # Its Company profile's summary, if one has been looked up.
  def company_summary = company&.profile&.summary.presence

  # The owner names the Company of an Opportunity whose Company is still unknown: an existing
  # Company with that name (case, punctuation and legal suffix aside: OrganizationName) is used,
  # otherwise a new one is made.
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

  # Those taking part in it, in any part, who are on none of its Interviews: the People list matches
  # the eligible ones under their name, as an Interview row matches everyone on it (contact profiles
  # spec, sections 4 and 10).
  def people_on_no_interview
    Contact.where(id: participants.select(:contact_id))
           .where.not(id: InterviewContact.where(interview: interviews).select(:contact_id))
  end

  # The owner sets contact's parts here by hand, when email gave them a wrong one: they take
  # exactly parts (at least one), locked so that email adds no other until the owner unlocks them.
  # A new hiring manager part can make them due a search, as one from email does.
  def set_parts_by_hand!(contact, parts)
    parts = Participant::PARTS.values & Array(parts).map(&:to_s)
    raise ArgumentError, "a Contact taking part keeps at least one part" if parts.empty?

    transaction do
      participants.where(contact:).where.not(part: parts).destroy_all
      parts.each { participants.find_or_create_by!(contact:, part: _1) }
      participants.where(contact:).update_all(by_hand: true)
    end
    participants.reset
  end

  # Email can give contact other parts here again.
  def unlock_parts!(contact)
    participants.where(contact:).update_all(by_hand: false)
    participants.reset
  end

  # Interviews with a time first, in time order, then proposed ones in the order they came.
  def interviews_in_order
    interviews.sort_by { [ _1.starts_at ? 0 : 1, _1.starts_at || _1.created_at, _1.id ] }
  end

  # The owner removes an Opportunity that was never a real one, together with any merged into it.
  # Its Emails that now relate to no Opportunity become Lookalikes, so they stay out of the tracker.
  def remove_as_not_a_job!
    transaction do
      removed = merged_family
      email_ids = OpportunityEmail.where(opportunity_id: removed.map(&:id)).pluck(:email_id).uniq
      # Merged-away ones first, deepest first, so no merged_into points at a removed Opportunity.
      removed.reverse_each(&:destroy!)
      Email.checked.where(id: email_ids).where.missing(:opportunity_emails).find_each do |email|
        email.update!(relevant: false, relevance_reason: NOT_A_JOB)
      end
    end
  end

  # Stores a Stage change and moves to its Stage, closing every open Follow-up at a final one. Only
  # StageChanges calls this, inside the Opportunity's lock, having checked its rules.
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

  private

  def search_people = Contact.taking_part_in(Opportunity.where(id:)).find_each { LinkedinSearch.start_if_due(_1) }

  # Itself, then every Opportunity merged into it, directly or down a chain, parents before children.
  def merged_family
    family = [ self ]
    family.each { |opportunity| family.concat(Opportunity.where(merged_into_id: opportunity.id).where.not(id: family.map(&:id)).to_a) }
    family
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
