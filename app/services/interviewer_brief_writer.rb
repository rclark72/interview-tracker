# Writes one Interviewer brief (docs/contact-profiles-spec.md section 7) with the provider's
# stronger model (Setting::STRONGER_MODELS): who they are, common ground, what they are likely to
# probe, and openers, about 150 to 250 words, mostly bullets. It reads the Contact profile (with
# each position's description, the skills and the web findings), the Role, the Company profile's
# summary, the Interview's kind and notes, and the Owner profile; never Emails or Conversations.
#
# Common ground comes only from the Owner profile: without one none is asked for, and the brief
# keeps none (InterviewerBrief#without_owner_profile?), so the page says where to add it. For
# someone in recruiting or talent acquisition it probes screening topics. A bullet keeps a link
# only when its source is one of the profile's web findings, so the brief never links a page
# nothing found. Nothing is kept when Not them deleted the profile while it wrote.
# Raises LlmClient::Failed, or Failed when the answer can't be read.
class InterviewerBriefWriter
  INSTRUCTIONS = <<~TEXT.freeze
    You write a short brief for a job seeker (the owner) about one person they will meet in an
    interview, from what LinkedIn and the web say about that person. About 150 to 250 words in all,
    mostly short bullets. Use only the facts given. Never guess. When the profile is thin, say so
    briefly in who_they_are.

    - who_they_are: at most two lines: their job and how long they have been there. Say plainly
      when they work in recruiting or talent acquisition.
    - talent_acquisition: true when they work in recruiting or talent acquisition.
    - common_ground: only facts in both their profile and the owner's profile: employers, schools,
      places, skills. Empty when there are none, or when no owner's profile is given.
    - likely_to_probe: from the Role, their job, and the interview's kind and notes. For someone in
      talent acquisition, screening topics instead: motivation, compensation, timeline and
      logistics.
    - openers: two or three questions the owner could ask them.

    Each bullet has a source_url: the URL of the web finding it is based on, exactly as given, or
    an empty string when it comes from LinkedIn or the other facts.
  TEXT

  BULLETS = Extraction::Schema.array(Extraction::Schema.object(
    text: { type: "string" },
    source_url: { type: "string", description: "a web finding's URL, or empty" }
  ))

  SCHEMA = Extraction::Schema.object(
    who_they_are: Extraction::Schema.array({ type: "string" }),
    talent_acquisition: { type: "boolean" },
    common_ground: BULLETS,
    likely_to_probe: BULLETS,
    openers: BULLETS
  ).freeze

  # The answer could not be read: worth trying again later.
  class Failed < StandardError; end

  def self.call(brief, **options)
    new(**options).call(brief)
  end

  def initialize(client: LlmClient.new(uses: :stronger_model), clock: -> { Time.current })
    @client = client
    @clock = clock
  end

  def call(brief)
    profile = brief.contact_profile
    owner = OwnerProfile.current&.then { _1 if _1.shows_facts? }
    answer = @client.call(instructions: INSTRUCTIONS, input: input(brief, profile, owner), schema: SCHEMA)
    raise Failed, "The answer could not be read." unless answer.parsed.is_a?(Hash)

    brief.with_lock do
      brief.update!(content: content(answer.parsed, profile, owner:), model: answer.model, written_at: @clock.call,
                    status: :written)
    end
    brief
  rescue ActiveRecord::RecordNotFound
    brief
  end

  private

  def input(brief, profile, owner)
    interview = brief.interview
    opportunity = interview.opportunity
    [
      "# The person\n#{profile.brief_facts}",
      ("# What the web says about them\n#{web_findings(profile).map { "- #{_1['text']} (#{_1['url']})" }.join("\n")}" if web_findings(profile).any?),
      "# The Role\n#{role(opportunity)}",
      ("# The Company\n#{opportunity.company.profile.summary}" if opportunity.company&.profile&.summary.present?),
      "# The interview\nKind: #{interview.kind.humanize}#{"\nNotes: #{interview.notes}" if interview.notes.present?}",
      ("# The owner's profile\n#{owner.brief_facts}" if owner)
    ].compact.join("\n\n")
  end

  def role(opportunity)
    {
      "Company" => opportunity.company_name, "Title" => opportunity.role_title, "Level" => opportunity.role_level,
      "Location" => opportunity.role_location, "Remote" => opportunity.role_remote, "Details" => opportunity.role_other_details
    }.compact_blank.map { "#{_1}: #{_2}" }.join("\n").presence || "Not known"
  end

  def web_findings(profile) = Array(profile.web_findings).grep(Hash)

  def content(answer, profile, owner:)
    urls = web_findings(profile).map { _1["url"] }
    {
      "who_they_are" => Array(answer["who_they_are"]).grep(String).filter_map { _1.squish.presence },
      "talent_acquisition" => answer["talent_acquisition"] == true,
      "common_ground" => (bullets(answer["common_ground"], urls) if owner),
      "likely_to_probe" => bullets(answer["likely_to_probe"], urls),
      "openers" => bullets(answer["openers"], urls)
    }
  end

  def bullets(items, urls)
    Array(items).grep(Hash).filter_map do |item|
      text = item["text"].to_s.squish.presence
      { "text" => text, "url" => (item["source_url"] if urls.include?(item["source_url"])) } if text
    end
  end
end
