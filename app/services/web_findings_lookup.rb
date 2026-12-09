# Looks up what the web says about one Contact profile's person (docs/contact-profiles-spec.md
# section 6): once per Contact profile lookup, right after the profile arrives, with the provider's
# stronger model (Setting::STRONGER_MODELS) searching the web at most WEB_SEARCHES times, anchored
# on the name and current Company from the confirmed profile. Every brief for the person reuses
# what it keeps.
#
# The model reports, for each finding, what kind of work it is and whether its source names the
# person and their Company; the lookup keeps only professional work whose source names both, with
# a source URL, as short lines stored on the profile. They replace what an earlier lookup kept.
# Nothing is kept when Not them deleted the profile, or a new URL was pasted, while it searched.
# Raises LlmClient::Failed, or Failed when the answer can't be read.
class WebFindingsLookup
  WEB_SEARCHES = 3
  MAX_FINDINGS = 8
  # Professional work only (section 6); anything else is "other" and dropped.
  KINDS = %w[talk article blog_post podcast open_source patent press_quote].freeze

  INSTRUCTIONS = <<~TEXT.freeze
    You look up one person on the web for a job seeker who is about to be interviewed by them. Use
    at most #{WEB_SEARCHES} web searches. Search for the person's name together with their company.

    Report what reliable sources say about their professional work only: talks, articles, blog
    posts, podcasts, open-source work, patents and press quotes. Never report personal social
    media, family, home, health or politics. People share names, so report a finding only when its
    source names this person together with their current or one of their past companies.

    For each finding, at most #{MAX_FINDINGS}:
    - text: one short line saying what they did, under 20 words.
    - source_url: the full https URL of the page that says it.
    - kind: talk, article, blog_post, podcast, open_source, patent or press_quote; other for
      anything else.
    - names_person: whether the source names the person.
    - names_company: whether the source names their current or a past company.
    When you find nothing, answer with no findings. Never guess.
  TEXT

  SCHEMA = Extraction::Schema.object(
    findings: Extraction::Schema.array(Extraction::Schema.object(
      text: { type: "string" },
      source_url: { type: "string" },
      kind: { type: "string", enum: [ *KINDS, "other" ] },
      names_person: { type: "boolean" },
      names_company: { type: "boolean" }
    ))
  ).freeze

  # The answer could not be read: worth trying again later.
  class Failed < StandardError; end

  def self.call(profile, **options)
    new(**options).call(profile)
  end

  def initialize(client: LlmClient.new(stronger: true))
    @client = client
  end

  def call(profile)
    linkedin_url = profile.linkedin_url
    answer = @client.call(instructions: INSTRUCTIONS, input: input(profile), schema: SCHEMA, web_searches: WEB_SEARCHES).parsed
    raise Failed, "The answer could not be read." unless answer.is_a?(Hash)

    profile.with_lock do
      next unless profile.linkedin_url == linkedin_url

      profile.update!(web_findings: kept(answer["findings"]), web_findings_status: :found)
    end
    profile
  rescue ActiveRecord::RecordNotFound
    profile
  end

  private

  def input(profile)
    lines = [ "Name: #{profile.name}" ]
    lines << "Current job: #{[ profile.current_title, profile.current_company_name ].compact.join(' at ')}" if profile.current_company_name
    past = profile.past_experience.filter_map { _1[:company] }.uniq - [ profile.current_company_name ]
    lines << "Past companies: #{past.join(', ')}" if past.any?
    lines.join("\n")
  end

  def kept(findings)
    Array(findings).grep(Hash).filter_map do |finding|
      next unless KINDS.include?(finding["kind"]) && finding["names_person"] == true && finding["names_company"] == true

      text = finding["text"].to_s.squish.presence
      url = url(finding["source_url"])
      { "text" => text, "url" => url } if text && url
    end.uniq { _1["url"] }.first(MAX_FINDINGS)
  end

  def url(value)
    value = value.to_s.strip
    value if value.match?(%r{\Ahttps?://[^\s/]+\.[^\s]+\z}i)
  end
end
