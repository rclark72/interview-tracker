# PROTOTYPE, throwaway. Answers "where do Contact profiles and interviewer briefs show up, and how
# do their states look?" for the map "Insight on interviewers from LinkedIn" (ticket: Where Contact
# profiles and interviewer briefs show up).
#
# Three variants on the existing Opportunity page, development only: /opportunities/:id?variant=A|B|C
#   A  On the Interview: each Interview becomes a wide row; each person on it has their Contact
#      profile and their brief folded right there.
#   B  People panel: a People panel beside Company holds every Contact profile and the matching;
#      the Interview cards keep their size and open the briefs in a popover.
#   C  Pages of their own: a Contact page holds the profile and matching, an Interview prep page
#      holds the briefs; matching also asks in the Review list.
#
# Nothing is fetched and nothing is saved: every Contact profile, Possible match and brief is
# made up here. ?state= picks the state of the focus person (Kofi Mensah, an interviewer with no
# email); the others always show a finished profile and brief.
module Prototype
  class ContactProfiles
    VARIANTS = { "A" => "On the Interview", "B" => "People panel", "C" => "Pages of their own" }.freeze

    STATES = {
      "ready" => "Profile and brief ready",
      "off" => "No Apify key: feature hidden",
      "searching" => "Searching for Possible matches",
      "matches" => "Possible matches to confirm",
      "find" => "No company LinkedIn URL: Find on LinkedIn button",
      "name_only" => "Name-only search: strangers warning",
      "email_only" => "Email-only Contact: paste a URL",
      "not_found" => "None of these: not found",
      "looking_up" => "Confirmed, looking up the profile",
      "brief_writing" => "Profile in, brief being written",
      "no_owner" => "No Owner profile: brief without common ground",
      "mismatch" => "LinkedIn says they work elsewhere",
      "looking_up_again" => "Looking up again (old facts stay)",
      "failed_reach" => "Couldn't reach LinkedIn",
      "failed_key" => "Apify key failing: waiting",
      "brief_waiting" => "LLM key failing: brief waiting"
    }.freeze

    Person = Struct.new(:key, :name, :parts, :email, :state, :profile, :matches, :brief, keyword_init: true) do
      def initials = name.split(/[\s.@]+/).map { _1[0] }.join.first(2).upcase
      def first_name = name.split.first
      def ready? = %w[ready brief_writing no_owner mismatch looking_up_again failed_key brief_waiting].include?(state) && profile
      def matching? = %w[searching matches find name_only email_only not_found].include?(state)
      def hidden? = state == "off"
      # The one line under a name, wherever a person is listed.
      def status_line
        case state
        when "searching" then "Looking for them on LinkedIn…"
        when "matches" then "#{matches.size} Possible matches: is one of them #{first_name}?"
        when "find" then "Not looked for on LinkedIn yet"
        when "name_only" then "#{matches.size} Possible matches, by name only"
        when "email_only" then "No name yet, so no search"
        when "not_found" then "Not found on LinkedIn"
        when "looking_up" then "Looking up their LinkedIn profile…"
        when "failed_reach" then "Couldn't reach LinkedIn"
        else profile&.dig(:headline)
        end
      end
    end

    attr_reader :variant, :state, :opportunity

    def initialize(opportunity, params)
      @opportunity = opportunity
      @variant = VARIANTS.key?(params[:variant]) ? params[:variant] : "A"
      @state = STATES.key?(params[:state]) ? params[:state] : "ready"
    end

    def people = @people ||= build_people

    def person(key) = people.fetch(key.to_s)

    # Who is on an Interview, by the demo Contact's name.
    def people_on(interview)
      interview.contacts.filter_map { |contact| people.values.find { _1.name == contact.name } || email_only_for(contact) }
    end

    def email_only_for(contact)
      people["kofi"] if state == "email_only" && contact.name == "Kofi Mensah"
    end

    def hidden? = state == "off"

    def needs_you
      people.values.select { %w[matches name_only email_only].include?(_1.state) }
    end

    def url(**overrides)
      { variant:, state: }.merge(overrides).compact
    end

    private

    def build_people
      kofi_state = state
      {
        "kofi" => Person.new(key: "kofi", name: kofi_state == "email_only" ? "kofi.m@spotify.com" : "Kofi Mensah",
                             parts: [ "Interviewer" ], email: nil, state: kofi_state,
                             profile: (kofi_profile unless %w[off searching matches find name_only email_only not_found looking_up failed_reach].include?(kofi_state)),
                             matches: (kofi_state == "name_only" ? name_only_matches : kofi_matches), brief: kofi_brief),
        "wei" => Person.new(key: "wei", name: "Wei Chen", parts: [ "Hiring manager", "Interviewer" ], email: "weichen@spotify.com",
                            state: state == "off" ? "off" : "ready", profile: wei_profile, matches: [], brief: wei_brief),
        "dana" => Person.new(key: "dana", name: "Dana Ortiz", parts: [ "Recruiter", "Interviewer" ], email: "dana.ortiz@spotify.com",
                             state: state == "off" ? "off" : "ready", profile: dana_profile, matches: [], brief: dana_brief)
      }
    end

    def kofi_profile
      {
        url: "https://www.linkedin.com/in/kofimensah", slug: "kofimensah",
        headline: state == "mismatch" ? "Senior Staff Engineer at Lyft" : "Senior Staff Engineer, Platform Infrastructure at Spotify",
        location: "New York, NY",
        current: { title: "Senior Staff Engineer", company: state == "mismatch" ? "Lyft" : "Spotify", since: "Mar 2021" },
        about: "I build the paved roads other engineers drive on: internal developer platforms, service meshes, and the tooling that keeps 2,000 services boring.",
        experience: [
          { title: "Senior Staff Engineer", company: "Spotify", dates: "Mar 2021 – now" },
          { title: "Staff Engineer, Payments Infrastructure", company: "Stripe", dates: "2017 – 2021" },
          { title: "Software Engineer", company: "Google", dates: "2013 – 2017" }
        ],
        education: [ { school: "University of Michigan", what: "BSE, Computer Science", dates: "2009 – 2013" } ],
        skills: %w[Kubernetes Go gRPC Kafka Terraform Backstage Envoy GCP Distributed\ Systems Mentoring],
        looked_up: "8 Dec 2026",
        web: [ { text: "Spoke on golden paths for 2,000 services at a platform engineering conference, 2025", source: "events.example.com" } ]
      }
    end

    def kofi_matches
      [
        { name: "Kofi Mensah", headline: "Senior Staff Engineer, Platform Infrastructure at Spotify", location: "New York, NY", slug: "kofimensah" },
        { name: "Kofi Mensah", headline: "Engineering Manager at Spotify", location: "London, UK", slug: "kofi-mensah-4a2b17" },
        { name: "Kofi M.", headline: "Software Engineer II at Spotify", location: "Stockholm, Sweden", slug: "kofi-m-88c01" }
      ]
    end

    def name_only_matches
      [
        kofi_matches.first,
        { name: "Kofi Mensah", headline: "Audit Senior at Deloitte", location: "Accra, Ghana", slug: "kofi-mensah-cpa" },
        { name: "Kofi Mensah", headline: "PhD candidate, Mechanical Engineering", location: "Cambridge, MA", slug: "kmensah-mit" },
        { name: "Kofi Mensah", headline: "Founder at Sankofa Studio", location: "London, UK", slug: "kofimensah-design" }
      ]
    end

    def wei_profile
      {
        url: "https://www.linkedin.com/in/weichen-platform", slug: "weichen-platform",
        headline: "Director of Engineering, Developer Platform at Spotify", location: "New York, NY",
        current: { title: "Director of Engineering", company: "Spotify", since: "Jun 2019" },
        about: nil,
        experience: [
          { title: "Director of Engineering", company: "Spotify", dates: "Jun 2019 – now" },
          { title: "Engineering Manager", company: "Etsy", dates: "2014 – 2019" }
        ],
        education: [ { school: "Carnegie Mellon University", what: "MS, Software Engineering", dates: "2010 – 2012" } ],
        skills: [ "Engineering Management", "Developer Experience", "Hiring" ], looked_up: "7 Dec 2026", web: []
      }
    end

    def dana_profile
      {
        url: "https://www.linkedin.com/in/danaortiz", slug: "danaortiz",
        headline: "Senior Technical Recruiter at Spotify", location: "New York, NY",
        current: { title: "Senior Technical Recruiter", company: "Spotify", since: "Jan 2023" },
        about: nil,
        experience: [ { title: "Senior Technical Recruiter", company: "Spotify", dates: "Jan 2023 – now" },
                      { title: "Technical Recruiter", company: "Hired", dates: "2019 – 2022" } ],
        education: [ { school: "Fordham University", what: "BA, Psychology", dates: "2013 – 2017" } ],
        skills: [ "Technical Recruiting", "Sourcing" ], looked_up: "20 Nov 2026", web: []
      }
    end

    def kofi_brief
      {
        written: "8 Dec 2026",
        who: [ "Senior Staff Engineer on Spotify's Platform Infrastructure, there since March 2021 (almost 4 years).",
               "Before that 4 years on Stripe's payments infrastructure, and 4 at Google." ],
        common: (state == "no_owner" ? nil : [ "You were both at Stripe: you 2018 – 2020, Kofi 2017 – 2021.", "You both list Kubernetes, Go and Terraform." ]),
        probe: [ "Designing an internal platform other teams adopt willingly: golden paths, not mandates.",
                 "Running Kubernetes and a service mesh at a scale of thousands of services.",
                 "Migrations: moving teams off an old platform without stopping them.",
                 "Staff-level influence: a technical decision you drove across teams." ],
        openers: [ "What does a golden path look like at Spotify today, and where do teams still leave it?",
                   "What would you want a new Staff engineer on Platform to own in their first six months?",
                   "Your talk on 2,000 services: what changed since you gave it? (source)" ],
        source: "events.example.com"
      }
    end

    def wei_brief
      {
        written: "7 Dec 2026",
        who: [ "Director of Engineering, Developer Platform, at Spotify since June 2019. The hiring manager for this Role." ],
        common: [ "You both lived in New York." ],
        probe: [ "Why Platform, and why now: what you want from your next role.",
                 "How you'd work with product teams who are your customers.",
                 "Technical depth in the follow-up to the coffee chat." ],
        openers: [ "What would make this hire a success a year from now?", "How does Platform decide what to build next?" ]
      }
    end

    def dana_brief
      {
        written: "20 Nov 2026",
        who: [ "Senior Technical Recruiter at Spotify since January 2023. Works in talent acquisition, so this is a screening call." ],
        common: nil,
        probe: [ "Why you're looking, and why Spotify.", "Compensation expectations.", "Your timeline and other processes.", "Location and working arrangements." ],
        openers: [ "What does the rest of the process look like, and how long does it usually take?", "What's the team's office pattern?" ]
      }
    end
  end
end
