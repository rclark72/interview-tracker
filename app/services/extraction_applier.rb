# Turns an answered main Extraction into changes to Opportunities, Companies and Agencies
# (release one spec, section 9). Changes take effect at once; the uncertain or consequential ones
# raise a Flag for the owner to confirm or undo.
#
# - relevant: false marks the Email a Lookalike, checked, with the reason. So does an Email naming
#   several new openings that wasn't written to the owner personally: a mass alert or mailshot.
# - Each entry of the answer matches a candidate Opportunity or starts a new one, at Prospect
#   unless the Email names another Stage. One entry per opening, so several openings start several.
# - Companies and Agencies are found by their own domain, then by name, else made.
# - An empty field is filled, on any Opportunity including a final one. A field with a value, or a
#   Locked field, gets a Suggested change instead.
# - Stages only move forward, or to Rejected or Withdrawn; nothing leaves a final Stage. A related
#   Email on a Ghosted Opportunity returns it to the Stage it had before. A screen is Screening: an
#   Email naming Interviewing whose only Interviews are phone screens names Screening instead. An
#   invite from a recruiter that names no one from the hiring team is a phone screen, whatever
#   form it takes.
#
# - The people the Email names become Contacts and Participants (see People), and its Interviews
#   are made, matched, moved or cancelled, with the calendar invites' reading winning (see
#   Interviews).
# - An Automatic merge when the tracker is sure two Opportunities are the same (see AutomaticMerge),
#   else a Merge suggestion when two open Opportunities share a Company and have similar Role
#   titles, or the Email reveals a Company that already has an open Opportunity.
#
# - The Email's Follow-ups are added, and the Deadlines it says are done are closed (see
#   FollowUps). Follow-ups never raise a Flag.
class ExtractionApplier
  ROLE_FIELDS = {
    "title" => "role_title", "level" => "role_level", "location" => "role_location",
    "remote" => "role_remote", "employment_type" => "role_employment_type",
    "compensation" => "role_compensation", "posting_link" => "role_posting_url",
    "other_details" => "role_other_details"
  }.freeze

  NOT_PERSONAL = "Names several openings but was not written to the owner personally: a mass alert or mailshot.".freeze

  def self.call(extraction)
    raise ArgumentError, "Extraction #{extraction.id} has no answer to apply" unless extraction.answered?

    new(extraction).call
  end

  def initialize(extraction)
    @extraction = extraction
    @email = extraction.email
    @answer = extraction.answer
    @started = []
    @invites = CalendarInvite.read(@email.raw_source)
  end

  # Returns the Opportunities the Email was applied to; empty for a Lookalike.
  def call
    return [] unless @extraction.main? && @email.unprocessed?

    ApplicationRecord.transaction do
      if !@answer["relevant"]
        lookalike!(@answer["reason"])
      elsif mailshot?
        lookalike!(NOT_PERSONAL)
      else
        @email.update!(processing_state: :checked, relevant: true, relevance_reason: @answer["reason"])
        entries = @answer["opportunities"]
        entries.map { |entry| apply_entry(entry, claim_invites: entries.one?) }
      end
    end
  end

  private

  def lookalike!(reason)
    @email.update!(processing_state: :checked, relevant: false, relevance_reason: reason)
    []
  end

  # Several new openings are only real when the Email was written to the owner personally.
  def mailshot?
    new_openings = @answer["opportunities"].count { |entry| entry.dig("match", "id") == "new" }
    new_openings > 1 && (@email.bulk? || !to_owner?)
  end

  def to_owner?
    recipients = [ *@email.to_addresses, *@email.cc_addresses ].map { ContactAddress.normalize(_1) }
    recipients.intersect?(owner_addresses)
  end

  def owner_addresses
    @owner_addresses ||= Inbox.pluck(:address).map { ContactAddress.normalize(_1) }
  end

  def apply_entry(entry, claim_invites:)
    entry = recruiter_screen(entry)
    entry = entry.merge("stage_change" => screen_stage(entry))
    company = organization(Company, entry["company"], reason: :new_company)
    agency = organization(Agency, entry["agency"], reason: :new_agency)
    opportunity = match_or_start(entry, company:, agency:)
    OpportunityEmail.find_or_create_by!(opportunity:, email: @email)

    company_was_blank = opportunity.company_id.nil?
    fill(opportunity, "company_id", company&.id)
    fill(opportunity, "agency_id", agency&.id)
    ROLE_FIELDS.each { |key, field| fill(opportunity, field, entry.dig("role", key).presence) }
    move_stage(opportunity, entry["stage_change"]) unless @started.include?(opportunity.id)
    apply_people(opportunity, entry, claim_invites:)
    FollowUps.new(opportunity, email: @email).apply!(asks: entry["follow_ups"], completed: entry["completed_follow_ups"])
    revealed = company_was_blank && opportunity.company_id && !@started.include?(opportunity.id)
    merge_or_suggest(opportunity, revealed:)
  end

  def apply_people(opportunity, entry, claim_invites:)
    people = People.new(opportunity, owner_addresses:, email: @email)
    entry["participants"].each do |participant|
      people.participant!(name: participant["name"], address: participant["email"], part: participant["part"],
                          works_for: participant["works_for"])
    end
    Interviews.new(opportunity, email: @email, people:, flag: method(:flag))
              .apply!(entry["interviews"], @invites, claim_unknown: claim_invites)
  end

  # Opportunities that are still going: open or Ghosted, and not merged away.
  def live?(opportunity)
    Extraction::Candidates::SHORTLIST_STAGES.include?(opportunity.stage) && opportunity.merged_into_id.nil?
  end

  # Against the other live Opportunities at its Company: an Automatic merge with each one the
  # tracker is sure of, else a Merge suggestion with all of them when this Email revealed the
  # Company, or with those of a similar Role title. Two openings this Email started side by side
  # were named apart, so they are never merged or suggested. Returns the Opportunity that carries
  # on, which is another one when this one was merged away.
  def merge_or_suggest(opportunity, revealed:)
    return opportunity unless opportunity.company_id && live?(opportunity)

    others = Opportunity.unmerged.where(company_id: opportunity.company_id, stage: Extraction::Candidates::SHORTLIST_STAGES)
                        .where.not(id: opportunity.id).order(:id).to_a
    others.each do |other|
      next if @started.include?(opportunity.id) && @started.include?(other.id)

      if (merge = AutomaticMerge.merge_if_sure!(opportunity, other, revealed:, email: @email))
        opportunity = merge.kept
      elsif revealed
        MergeSuggestion.suggest!(opportunity, other, reason: :revealed_company, email: @email)
      elsif RoleTitle.similar?(opportunity.role_title, other.role_title)
        MergeSuggestion.suggest!(opportunity, other, reason: :similar_role, email: @email)
      end
    end
    opportunity
  end

  def match_or_start(entry, company:, agency:)
    match = entry["match"]
    opportunity = if match["id"] == "new"
      start(entry["stage_change"], company:, agency:).tap { @started << _1.id }
    else
      Opportunity.find(match["id"]).kept_opportunity
    end

    change = match["id"] == "new" ? :created : :matched
    flag(opportunity, :low_confidence, change:) if match["confidence"] == "low"
    flag(opportunity, :several_candidates, change:) if @extraction.candidate_ids.size > 1
    opportunity
  end

  # A new Opportunity starts at the Stage the Email names, else Prospect.
  def start(stage_change, company:, agency:)
    stage = stage_change&.fetch("stage") || Stage::OPEN.first
    opportunity = Opportunity.start!(stage:, cause: :email, email: @email, at: @email.sent_at, company:, agency:)
    flag_stage(opportunity.stage_changes.sole, stage_change) if stage_change
    opportunity
  end

  # A Company or Agency by its own domain, then by name with case, punctuation and legal suffix
  # aside (OrganizationName, ADR 0004), else a new one with a Flag.
  def organization(klass, found, reason:)
    name = found&.dig("name").presence
    domain = found&.dig("domain").presence
    return if name.nil? && domain.nil?

    record = (klass.for_domain(domain) if domain)
    record ||= klass.named(name) if name
    return add_domain(record, domain) if record
    return if name.nil?

    klass.new(name:).tap do |created|
      add_domain(created, domain)
      created.save!
      flag(created, reason, change: :created, after: name)
    end
  end

  # Fills a Company's or Agency's empty domain list with a domain that can identify it.
  def add_domain(record, domain)
    return record if domain.nil? || record.domains.any?

    candidate = OrganizationDomain.new(organization: record, domain:)
    record.domains << candidate if candidate.valid?
    record
  end

  # Fills an empty, unlocked field; anything else that differs becomes a Suggested change.
  def fill(opportunity, field, value)
    return if value.nil? || value.to_s == opportunity[field].to_s

    if opportunity[field].blank? && !opportunity.locked_field?(field)
      opportunity.update!(field => value)
    elsif !opportunity.suggested_changes.open.for_field(field).exists?(proposed_value: value.to_s)
      opportunity.suggested_changes.create!(field_name: field, proposed_value: value.to_s, email: @email)
    end
  end

  # An invite from a recruiter that names no one from the hiring team is a screen, even when it is
  # a video, recorded or AI-platform interview the LLM can't call a phone screen. Its Interviews of
  # kind other become phone screens; technical and onsite rounds keep their kind.
  def recruiter_screen(entry)
    return entry unless from_recruiter?(entry) && recruiters_only?(entry)

    interviews = entry["interviews"].map do |item|
      item["kind"] == Interview::KINDS[:other] ? item.merge("kind" => Interview::KINDS[:phone_screen]) : item
    end
    entry.merge("interviews" => interviews)
  end

  def from_recruiter?(entry)
    sender = ContactAddress.normalize(@email.from_address.to_s)
    entry["participants"].any? do |person|
      person["part"] == Participant::PARTS[:recruiter] && person["email"].present? &&
        ContactAddress.normalize(person["email"]) == sender
    end
  end

  # Nobody but recruiters: no hiring manager or interviewer among the people, and no one on an
  # Interview who isn't one of the recruiters.
  def recruiters_only?(entry)
    people = entry["participants"]
    return false unless people.all? { _1["part"] == Participant::PARTS[:recruiter] }

    recruiters = people.filter_map { _1["name"]&.strip&.downcase }
    entry["interviews"].all? { |item| Array(item["people"]).all? { recruiters.include?(_1.to_s.strip.downcase) } }
  end

  # Invites to a recruiter screen often read "please interview with", and the LLM takes that for
  # Interviewing. When every Interview the entry names is a phone screen, it is Screening.
  def screen_stage(entry)
    stage_change = entry["stage_change"]
    kinds = entry["interviews"].map { _1["kind"] }
    screens_only = kinds.any? && kinds.all?(Interview::KINDS[:phone_screen])
    return stage_change unless stage_change&.fetch("stage") == "interviewing" && screens_only

    stage_change.merge("stage" => "screening")
  end

  # StageChanges decides what the Email's Stage does, and which moves it makes are Flagged.
  def move_stage(opportunity, stage_change)
    read = StageChanges.read_from_email(opportunity, stage_change&.fetch("stage"), email: @email)
    flag_stage(read.change, stage_change) if read.moved?
  end

  def flag_stage(change, stage_change)
    StageChanges.flag_read!(change, low_confidence: stage_change["confidence"] == "low")
  end

  def flag(record, reason, change:, field: nil, before: nil, after: nil)
    Flag.create!(record:, reason:, change_kind: change, field_name: field, before_value: before,
                 after_value: after, email: @email)
  end
end
