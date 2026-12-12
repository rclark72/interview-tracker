# A change already made from an Email that the owner should check, because it was uncertain or
# consequential (release one spec, section 9), or a move to Ghosted when the Quiet period ran out
# (section 11), which has no Email, or an Automatic merge of two Opportunities or two Companies, or
# a folded Interview. It keeps what changed, before and after, so the owner can confirm it or undo
# it from the Review list.
class Flag < ApplicationRecord
  class CannotUndo < StandardError; end

  STATES = { open: "open", confirmed: "confirmed", undone: "undone" }.freeze

  # created: the Email started the record. matched: the Email was linked to an Opportunity.
  # field: a field was filled. stage: the Stage moved. profile: a Company profile was looked up
  # that may be the wrong company. merged: two records were merged automatically. folded: a
  # proposed Interview was folded into another one, as the same conversation.
  CHANGE_KINDS = {
    created: "created", matched: "matched", field: "field", stage: "stage", profile: "profile", merged: "merged",
    folded: "folded"
  }.freeze

  REASONS = {
    low_confidence: "low_confidence",
    new_company: "new_company",
    new_agency: "new_agency",
    several_candidates: "several_candidates",
    offer_or_final_stage: "offer_or_final_stage",
    quiet_period: "quiet_period",
    profile_by_name: "profile_by_name",
    profile_website_mismatch: "profile_website_mismatch",
    automatic_merge: "automatic_merge",
    renamed_to_taken_name: "renamed_to_taken_name",
    same_interview: "same_interview"
  }.freeze

  # The Stages whose arrival is always flagged.
  FLAGGED_STAGES = %w[offer rejected withdrawn].freeze

  belongs_to :record, polymorphic: true
  belongs_to :email, optional: true

  enum :state, STATES, validate: true
  enum :change_kind, CHANGE_KINDS, validate: true
  enum :reason, REASONS, validate: true

  validates :field_name, presence: true, if: -> { field? || stage? }
  validates :email, presence: true, unless: -> { quiet_period? || profile? || merged? || folded? }

  # The Opportunity the owner opens to see this change: the record itself, a Merge's or an
  # Interview's own Opportunity, else the Opportunity the Email gave this Company or Agency to.
  def opportunity
    return record if record.is_a?(Opportunity)
    return record.opportunity if record.is_a?(Merge) || record.is_a?(Interview)
    return record.opportunities.first unless email

    email.opportunities.find { _1.public_send(organization_key) == record_id } || record.opportunities.first
  end

  # Confirming a Company profile says it is the right company, so it may now show the Company is
  # the same as another (AutomaticCompanyMerge), once the confirm is saved.
  def confirm!
    update!(state: :confirmed)
    AutomaticCompanyMerge.merge_if_sure!(record) if profile?
  end

  # Reverses the change. Every move back is a hand Stage change, which is also how a move to
  # Ghosted is undone. A change the owner has since overtaken is refused rather than clobbered.
  def undo!
    transaction do
      case change_kind
      when "stage" then undo_stage!
      when "field" then undo_field!
      when "matched" then record.is_a?(Interview) ? undo_interview_update! : unlink_email!
      when "created" then undo_new_record!
      when "profile" then record.profile&.wrong_company!
      when "merged" then record.undo!
      when "folded" then InterviewDuplicates.split!(record, JSON.parse(before_value))
      end
      # Undoing a new record removes the record, and its Flags with it.
      update!(state: :undone) if Flag.exists?(id)
    end
  end

  private

  def organization_key
    record.is_a?(Agency) ? :agency_id : :company_id
  end

  # Back to the Stage before; a new Opportunity that started at this Stage goes back to Prospect.
  def undo_stage!
    unless record.stage == after_value
      raise CannotUndo, "#{record.display_name} has moved on to #{record.stage.humanize} since"
    end

    StageChanges.by_hand!(record, before_value || Stage::OPEN.first)
  end

  def undo_field!
    raise CannotUndo, "#{field_name.humanize} has changed since" unless record[field_name].to_s == after_value.to_s

    record.update!(field_name => before_value)
  end

  def undo_new_record!
    case record
    when Opportunity then undo_new_opportunity!
    when Interview then record.destroy!
    else undo_new_organization!
    end
  end

  # The Email was read as news about an Interview already known. What it changed isn't kept, so
  # it can't be put back from here.
  def undo_interview_update!
    raise CannotUndo, "the Email's update to this Interview isn't kept, so change the Interview by hand"
  end

  def unlink_email!
    OpportunityEmail.where(opportunity: record, email:).destroy_all
  end

  # The Email started this Opportunity. With nothing else on it, it goes; otherwise the Email is
  # taken off it and the rest stays.
  def undo_new_opportunity!
    if record.emails.where.not(id: email_id).exists?
      unlink_email!
    else
      record.destroy!
    end
  end

  # The Email named a Company or Agency that wasn't known. It comes off the Opportunities this
  # Email gave it to, and goes when nothing else uses it.
  def undo_new_organization!
    email.opportunities.where(organization_key => record_id).find_each { _1.update!(organization_key => nil) }
    record.destroy! unless record.opportunities.exists?
  end
end
