# Looks up one Company's Company profile: the facts from the LLM in use, searching the web at most
# WEB_SEARCHES times, and the brand colour from the Company's homepage (BrandColour). The logo is
# not fetched: it is hotlinked from Brandfetch when the page shows it.
#
# The lookup is anchored on the website the owner gave, else the Company's email domains, else its
# name alone, because names collide. A lookup by name, or one whose website matches none of the
# Company's email domains, is Flagged for the owner. The website never becomes an email domain.
# See docs/adr/0001-company-profiles-from-the-web.md.
class CompanyProfileLookup
  WEB_SEARCHES = 5

  INSTRUCTIONS = <<~TEXT.freeze
    You look up one company on the web for a job seeker who is interviewing there. Search the web,
    then answer with what reliable sources say about the company. Use the company's own site,
    LinkedIn, Crunchbase, Wikipedia, stock exchanges and reputable news.

    The company is identified by what you are given. When you are given a website or email domains,
    the company is the one that owns them, even if another company has the same name. When you are
    given only a name, pick the company a job seeker would most likely mean.

    If you cannot find the company, answer found: false and leave everything else empty.
    Never guess a fact. Leave a field empty, or null where it allows null, when sources don't say.
    - summary: one sentence on what the company does, under 25 words.
    - description: two to four plain sentences: what it sells, to whom, and how it makes money.
    - headcount: an employee range such as "51-200" or "about 1,200", with no year.
    - headquarters: city and country, or city and US state.
    - total_funding: total raised, such as "$120M". Empty for a public company or a bootstrapped one.
    - last_round: the latest round's name and size, such as "Series B, $40M".
    - last_round_on: its month and year, such as "March 2026".
    - website and linkedin_url: full https URLs.
    - sources: the URLs you relied on, at most five.
  TEXT

  SCHEMA = Extraction::Schema.object(
    found: { type: "boolean" },
    name: Extraction::Schema.text_or_empty,
    website: Extraction::Schema.text_or_empty,
    linkedin_url: Extraction::Schema.text_or_empty,
    summary: Extraction::Schema.text_or_empty,
    description: Extraction::Schema.text_or_empty,
    industry: Extraction::Schema.text_or_empty,
    headcount: Extraction::Schema.text_or_empty,
    headquarters: Extraction::Schema.text_or_empty,
    founded_year: Extraction::Schema.nullable("integer"),
    ownership: Extraction::Schema.nullable_enum(CompanyProfile::OWNERSHIPS.values),
    total_funding: Extraction::Schema.text_or_empty,
    last_round: Extraction::Schema.text_or_empty,
    last_round_on: Extraction::Schema.text_or_empty,
    sources: Extraction::Schema.array({ type: "string" })
  ).freeze

  TEXT_FIELDS = %w[summary description industry headcount headquarters total_funding last_round last_round_on].freeze

  # The lookup couldn't run or the answer was unusable: worth trying again later.
  class Failed < StandardError; end

  def self.call(company, **options)
    new(**options).call(company)
  end

  def initialize(client: LlmClient.new, brand_colour: BrandColour.new, clock: -> { Time.current })
    @client = client
    @brand_colour = brand_colour
    @clock = clock
  end

  def call(company)
    profile = company.profile || company.build_profile
    anchor = anchor_for(company, profile)
    answer = @client.call(instructions: INSTRUCTIONS, input: input(company, anchor), schema: SCHEMA,
                          web_searches: WEB_SEARCHES).parsed
    raise Failed, "The answer could not be read." unless answer.is_a?(Hash)

    company.transaction do
      company.flags.where(change_kind: :profile, state: :open).destroy_all
      if answer["found"]
        fill(profile, answer, looked_up_by: anchor.fetch(:by))
        flag(company, profile, anchor)
      else
        profile.assign_attributes(CompanyProfile::FACTS.index_with { nil }.merge("sources" => []))
        profile.update!(status: :not_found, looked_up_by: anchor.fetch(:by), looked_up_at: @clock.call,
                        failure_reason: "Nothing reliable was found about #{company.name}.")
      end
    end
    profile
  end

  private

  def anchor_for(company, profile)
    if profile.given_website
      { by: :website, website: profile.given_website }
    elsif company.domains.any?
      { by: :domain, domains: company.domain_names }
    else
      { by: :name }
    end
  end

  def input(company, anchor)
    lines = [ "Company name: #{company.name}" ]
    case anchor.fetch(:by)
    when :website then lines << "Its website: #{anchor.fetch(:website)}"
    when :domain then lines << "Its people email from: #{anchor.fetch(:domains).join(', ')}"
    else lines << "Only the name is known."
    end
    lines.join("\n")
  end

  def fill(profile, answer, looked_up_by:)
    website = url(answer["website"])
    profile.assign_attributes(
      **TEXT_FIELDS.index_with { answer[_1].to_s.squish.presence },
      website:,
      linkedin_url: url(answer["linkedin_url"]),
      founded_year: answer["founded_year"].is_a?(Integer) ? answer["founded_year"] : nil,
      ownership: CompanyProfile::OWNERSHIPS.value?(answer["ownership"]) ? answer["ownership"] : nil,
      sources: Array(answer["sources"]).filter_map { url(_1) }.uniq.first(5),
      brand_colour: (@brand_colour.call(website) if website),
      status: :found, looked_up_by:, looked_up_at: @clock.call, failure_reason: nil
    )
    profile.save!
  end

  # A lookup by name may have found a namesake; a website on none of the Company's email domains
  # may belong to another company. The website the owner gave is never flagged.
  def flag(company, profile, anchor)
    reason =
      case anchor.fetch(:by)
      when :name then :profile_by_name
      when :domain then :profile_website_mismatch unless matches?(profile.website, company.domain_names)
      end
    return unless reason

    company.flags.create!(change_kind: :profile, reason:, after_value: profile.website || company.name)
  end

  def matches?(website, domains)
    host = CompanyProfile.host_of(website)
    return false unless host

    domains.any? { |domain| host == domain || host.end_with?(".#{domain}") || domain.end_with?(".#{host}") }
  end

  def url(value)
    value = value.to_s.strip
    value if value.match?(%r{\Ahttps?://[^\s/]+\.[^\s]+\z}i)
  end
end
