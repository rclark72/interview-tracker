# The Demo's LinkedIn side (docs/contact-profiles-spec.md section 11): invented Contact profiles
# for the demo Contacts on Interviews and its hiring managers, an invented Owner profile so common
# ground shows, and Interviewer briefs written in advance for every demo Interview they are on.
# Nothing here is looked up or written by a call: the Demo never calls Apify, nor the LLM for briefs
# or web findings, so the profiles keep no web findings and no photo (initials show instead).
#
# Each record is in the same raw-record shape as Apify's full-profile actor gives
# (spec/fixtures/files/apify/a-full-profile.json has the same keys), but none of it is shared with
# the spec fixtures. The people are invented and their profile addresses all start
# linkedin.com/in/demo-, at the real Companies the demo uses. The Owner profile is the tracker's
# author's, from what the demo Emails already say of his career. Dates are counted back from when the
# Demo is loaded, as the rest of it is.
class DemoLoader
  class Linkedin
    # Each demo person, by the Contact's name: their current position (title, how many months ago it
    # started) and what else their profile says.
    PEOPLE = {
      "Priya Raman" => {
        headline: "Technical Recruiter, Infrastructure at Meta", location: "San Francisco Bay Area",
        now: [ "Technical Recruiter, Infrastructure", "Meta", 26 ],
        before: [ [ "Technical Recruiter", "Salesforce", 70, 27 ] ],
        school: [ "University of Michigan", "BA", "Psychology", 2012, 2016 ],
        skills: [ "Technical Recruiting", "Sourcing", "Interviewing", "Recruitment Marketing" ]
      },
      "Marcus Bell" => {
        headline: "Production Engineering Manager at Meta", location: "Menlo Park, California",
        now: [ "Production Engineering Manager, Infrastructure", "Meta", 52 ],
        before: [ [ "Site Reliability Engineer", "Dropbox", 100, 53 ], [ "Systems Engineer", "Rackspace", 140, 101 ] ],
        school: [ "Georgia Institute of Technology", "BS", "Computer Engineering", 2009, 2013 ],
        skills: [ "Kubernetes", "Linux", "Incident Management", "Python", "Distributed Systems" ],
        about: "I run a Production Engineering team that keeps Meta's storage and caching fleets healthy. " \
               "I care about calm on-call rotations and blameless postmortems."
      },
      "Dana Ortiz" => {
        headline: "Senior Technical Recruiter at Spotify", location: "New York, New York",
        now: [ "Senior Technical Recruiter, Platform", "Spotify", 30 ],
        before: [ [ "Recruiter", "Etsy", 66, 31 ] ],
        school: [ "New York University", "BA", "Communications", 2011, 2015 ],
        skills: [ "Technical Recruiting", "Interview Scheduling", "Sourcing" ]
      },
      "Wei Chen" => {
        headline: "Engineering Manager, Platform at Spotify", location: "Boston, Massachusetts",
        now: [ "Engineering Manager, Platform", "Spotify", 40 ],
        before: [ [ "Senior Software Engineer", "Heroku", 96, 41 ] ],
        school: [ "Carnegie Mellon University", "MS", "Software Engineering", 2012, 2014 ],
        skills: [ "Ruby on Rails", "PostgreSQL", "Kubernetes", "Platform Engineering", "Engineering Management" ]
      },
      "Kofi Mensah" => {
        headline: "Senior Software Engineer, Platform at Spotify", location: "Columbus, Ohio",
        now: [ "Senior Software Engineer, Platform", "Spotify", 22 ],
        before: [ [ "Software Engineer", "CoverMyMeds", 80, 23 ] ],
        school: [ "The Ohio State University", "BS", "Computer Science", 2013, 2017 ],
        skills: [ "Go", "Kubernetes", "Ruby on Rails", "Observability" ]
      },
      "Ola Nwosu" => {
        headline: "Engineering Manager, Data at Dell Technologies", location: "Austin, Texas",
        now: [ "Engineering Manager, Data", "Dell Technologies", 34 ],
        before: [ [ "Senior Data Engineer", "Indeed", 84, 35 ] ],
        school: [ "Rochester Institute of Technology", "BS", "Computer Science", 2008, 2012 ],
        skills: [ "Python", "Apache Spark", "PostgreSQL", "Data Engineering", "Engineering Management" ]
      },
      "Greta Lindqvist" => {
        headline: "Principal Technical Recruiter at Capital One", location: "McLean, Virginia",
        now: [ "Principal Technical Recruiter", "Capital One", 60 ],
        before: [ [ "Recruiter", "Booz Allen Hamilton", 110, 61 ] ],
        school: [ "Virginia Tech", "BA", "Economics", 2007, 2011 ],
        skills: [ "Technical Recruiting", "Executive Search", "Offer Negotiation" ]
      },
      "Hana Ito" => {
        headline: "Senior Technical Recruiter at GitLab", location: "Seattle, Washington",
        now: [ "Senior Technical Recruiter", "GitLab", 28 ],
        before: [ [ "Recruiter", "Automattic", 64, 29 ] ],
        school: [ "University of Washington", "BA", "Sociology", 2012, 2016 ],
        skills: [ "Technical Recruiting", "Remote Hiring", "Sourcing" ]
      }
    }.freeze

    def initialize(now:)
      @now = now
    end

    # The owner, the tracker's author, from what the demo Emails say of his career; no dates, as they
    # say none.
    OWNER = {
      headline: "Engineering leader: Rails, Python and ML document pipelines", location: nil,
      now: [ "Staff Software Engineer", "TriumphPay", nil ],
      before: [ [ "Director of Engineering", "HaulHub", nil, nil ], [ "Engineering Manager", "CoverMyMeds", nil, nil ],
                [ "Founder", "Babl Media", nil, nil ] ],
      school: [ "Rochester Institute of Technology", "BS", "Computer Science", nil, nil ],
      skills: [ "Ruby on Rails", "Python", "Django", "PostgreSQL", "Kubernetes", "React", "Machine Learning",
                "Engineering Management" ]
    }.freeze

    # Each brief, by the person's name and the Interview's kind: who they are, common ground with the
    # Owner profile (empty when there is none), what they are likely to probe, and openers. %{since}
    # and %{tenure} say when their current position started and how long ago that is.
    BRIEFS = {
      [ "Priya Raman", "phone_screen" ] => {
        who_they_are: [ "Technical Recruiter for Infrastructure at Meta since %{since}, %{tenure}.",
                        "Works in recruiting; before Meta she recruited engineers at Salesforce." ],
        common_ground: [],
        likely_to_probe: [ "Why Production Engineering, and why now.", "Compensation expectations against the E5 band.",
                           "Timeline: other processes under way, and when you could start.",
                           "Whether three days a week in Menlo Park works for you." ],
        openers: [ "What does the Infrastructure team need most from this hire?",
                   "How many rounds follow the screen, and how long do they usually take?" ]
      },
      [ "Marcus Bell", "technical" ] => {
        who_they_are: [ "Production Engineering Manager, Infrastructure at Meta since %{since}, %{tenure}.",
                        "Before that a Site Reliability Engineer at Dropbox and a Systems Engineer at Rackspace." ],
        common_ground: [ "You both list Kubernetes and Python among your skills." ],
        likely_to_probe: [ "Systems design for a service with a large fleet behind it: capacity, failure and recovery.",
                           "Live troubleshooting: how you narrow down an incident from symptoms to cause.",
                           "On-call: how you keep it calm, which his profile says he cares about." ],
        openers: [ "What does a good on-call week look like on your team?",
                   "Which part of the storage and caching fleets takes the most of the team's time?",
                   "What would you want this hire to own in their first six months?" ]
      },
      [ "Marcus Bell", "onsite" ] => {
        who_they_are: [ "Production Engineering Manager, Infrastructure at Meta since %{since}, %{tenure}.",
                        "He would be your manager: Priya named him as the hiring manager." ],
        common_ground: [ "You both list Kubernetes and Python among your skills." ],
        likely_to_probe: [ "How you led teams through large changes, such as the Kubernetes move at HaulHub.",
                           "Blameless postmortems: one you ran, and what changed after it.",
                           "How you would work with the teams whose services run on the fleet." ],
        openers: [ "How do you decide what the team stops doing?",
                   "How does Production Engineering split work with the software teams it supports?" ]
      },
      [ "Dana Ortiz", "phone_screen" ] => {
        who_they_are: [ "Senior Technical Recruiter for Platform at Spotify since %{since}, %{tenure}.",
                        "Works in recruiting; recruited for Etsy before Spotify." ],
        common_ground: [],
        likely_to_probe: [ "What you are looking for next, and why Spotify's Platform team.",
                           "Compensation expectations for a remote Staff role in the US.",
                           "Timeline and other processes under way." ],
        openers: [ "What does the panel after this screen cover?",
                   "How does Spotify level Staff engineers on Platform?" ]
      },
      [ "Wei Chen", "technical" ] => {
        who_they_are: [ "Engineering Manager, Platform at Spotify since %{since}, %{tenure}.",
                        "Before that a Senior Software Engineer at Heroku, so close to Rails and Postgres at scale." ],
        common_ground: [ "You both list Ruby on Rails, PostgreSQL and Kubernetes among your skills.",
                         "You have both managed engineering teams." ],
        likely_to_probe: [ "Platform design: what you would build so product teams ship without waiting on you.",
                           "Postgres under load: migrations, locking and how you roll changes out safely.",
                           "Staff-level influence: a change you led across teams you didn't manage." ],
        openers: [ "What did running a platform at Heroku teach you that you use at Spotify?",
                   "Which platform problem would this hire take on first?",
                   "How does the team measure whether the platform is working for its users?" ]
      },
      [ "Kofi Mensah", "technical" ] => {
        who_they_are: [ "Senior Software Engineer, Platform at Spotify since %{since}, %{tenure}.",
                        "Before that a Software Engineer at CoverMyMeds." ],
        common_ground: [ "You both worked at CoverMyMeds.", "You both list Kubernetes and Ruby on Rails among your skills." ],
        likely_to_probe: [ "Hands-on design and code: Go services and how you test them.",
                           "Observability: what you measure on a platform service, and what you alert on.",
                           "Running services on Kubernetes day to day." ],
        openers: [ "What changed most for you moving from CoverMyMeds to Spotify?",
                   "What does the platform team's on-call look like from the engineer's side?" ]
      },
      [ "Wei Chen", "other" ] => {
        who_they_are: [ "Engineering Manager, Platform at Spotify since %{since}, %{tenure}.",
                        "The hiring manager; this is an informal coffee chat." ],
        common_ground: [ "You both list Ruby on Rails, PostgreSQL and Kubernetes among your skills.",
                         "You have both managed engineering teams." ],
        likely_to_probe: [ "What you want from your next team, and how you like to work.",
                           "How you'd fit a remote team across US time zones." ],
        openers: [ "What do you enjoy most about managing the Platform team?",
                   "What would make the next year a great one for the team?" ]
      },
      [ "Ola Nwosu", "phone_screen" ] => {
        who_they_are: [ "Engineering Manager, Data at Dell Technologies since %{since}, %{tenure}.",
                        "Before that a Senior Data Engineer at Indeed." ],
        common_ground: [ "You both studied Computer Science at Rochester Institute of Technology.",
                         "You both list Python, PostgreSQL and Engineering Management among your skills." ],
        likely_to_probe: [ "Managing a data team: how you grew one, as at CoverMyMeds and HaulHub.",
                           "Data pipelines: the ML-backed document pipeline at TriumphPay, and its trade-offs.",
                           "Working on site in Austin." ],
        openers: [ "What does the Data team own today, and what is it being asked to take on?",
                   "How is the team split between pipelines, platform and analytics?",
                   "Which topics from the Austin data meetup is the team working on now?" ]
      },
      [ "Greta Lindqvist", "onsite" ] => {
        who_they_are: [ "Principal Technical Recruiter at Capital One since %{since}, %{tenure}.",
                        "Works in recruiting; recruited at Booz Allen Hamilton before." ],
        common_ground: [],
        likely_to_probe: [ "Logistics for the four-hour loop and lunch with the team.",
                           "Compensation expectations for a Principal role, and timeline to decide.",
                           "Whether the hybrid schedule in McLean works for you." ],
        openers: [ "Who will I meet in each part of the loop?",
                   "When does the team expect to decide after the loop?" ]
      },
      [ "Hana Ito", "phone_screen" ] => {
        who_they_are: [ "Senior Technical Recruiter at GitLab since %{since}, %{tenure}.",
                        "Works in recruiting; before GitLab she recruited at Automattic, another all-remote company." ],
        common_ground: [],
        likely_to_probe: [ "Working all-remote and asynchronously, in writing.",
                           "Compensation expectations, which GitLab sets by location.",
                           "Timeline and other processes under way." ],
        openers: [ "How does the team run its interviews asynchronously?",
                   "What does the Senior Full-stack role own in its first quarter?" ]
      }
    }.freeze

    # Gives each demo person on an Interview at a Company, or with the hiring manager part, their
    # Contact profile, and a brief for each Interview they are on; and the owner their Owner profile.
    def call
      owner_profile
      people.each do |contact|
        profile = profile_for(contact)
        contact.interviews.each { brief(_1, profile) }
      end
    end

    private

    attr_reader :now

    # When the demo looked everyone up on LinkedIn: before its first Email.
    def looked_up_at = now - 55.days

    def owner_profile
      url = "#{LinkedinProfile::URL_PREFIX}demo-robert-clark"
      first, last = DemoLoader::OWNER_NAME.split(" ", 2)
      OwnerProfile.new(linkedin_url: url, slug: "demo-robert-clark")
                  .replace_with!(record(url, first, last, OWNER), photo: nil, looked_up_at:)
    end

    # Written the day before the Interview, or yesterday for one still to come.
    def brief(interview, profile)
      written_at = [ interview.starts_at, now ].compact.min - 1.day
      content = BRIEFS.fetch([ profile.contact.name, interview.kind ])
      months = PEOPLE.fetch(profile.contact.name)[:now].last
      words = { since: profile.current_since, tenure: tenure(months) }
      InterviewerBrief.create!(
        interview:, contact_profile: profile, model: Setting::STRONGER_MODELS.fetch("anthropic"), written_at:,
        content: { "who_they_are" => content[:who_they_are].map { format(_1, words) },
                   **%i[common_ground likely_to_probe openers].to_h { [ _1.to_s, bullets(content[_1]) ] } }
      )
    end

    # Bullets from LinkedIn, so none links a source: the Demo keeps no web findings.
    def bullets(lines) = lines.map { { "text" => _1, "url" => nil } }

    def tenure(months)
      years = (months / 12.0).round
      months < 18 ? "#{months} months" : "about #{years} years"
    end

    def people
      on_interviews = Contact.at_company.joins(:interviews)
      hiring_managers = Contact.at_company.joins(:participants).merge(Participant.hiring_manager)
      Contact.where(id: on_interviews).or(Contact.where(id: hiring_managers)).order(:id)
    end

    def profile_for(contact)
      person = PEOPLE.fetch(contact.name) { raise "#{contact.name} has no demo LinkedIn profile" }
      slug = "demo-#{contact.name.parameterize}"
      url = "#{LinkedinProfile::URL_PREFIX}#{slug}"
      first, last = contact.name.split(" ", 2)
      profile = ContactProfile.new(contact:, linkedin_url: url, slug:)
      profile.replace_with!(record(url, first, last, person), photo: nil, looked_up_at:)
      profile
    end

    # A full-profile record as Apify's actor gives it, with every key it has.
    def record(url, first, last, person)
      title, company, months = person[:now]
      current = position(title, company, from: months, to: :present)
      past = person[:before].map { |title, at, from, to| position(title, at, from:, to:) }
      school, degree, field, start, finish = person[:school]
      education = [ { "schoolName" => school, "description" => nil, "insights" => nil, "grade" => nil, "skills" => nil,
                      "schoolLinkedinUrl" => nil, "schoolId" => nil, "degree" => degree, "fieldOfStudy" => field,
                      "period" => ("#{start} - #{finish}" if start), "startDate" => year(start), "endDate" => year(finish),
                      "schoolLogo" => nil } ]
      skills = person[:skills].map { { "name" => _1, "positions" => [], "endorsements" => nil } }
      {
        "id" => nil, "publicIdentifier" => url.delete_prefix(LinkedinProfile::URL_PREFIX), "linkedinUrl" => url,
        "firstName" => first, "lastName" => last, "pronoun" => nil, "emails" => [], "headline" => person[:headline],
        "openToWork" => false, "hiring" => false, "premium" => false, "influencer" => false, "memorialized" => false,
        "creator" => false,
        "location" => { "linkedinText" => person[:location], "countryCode" => "US", "parsed" => nil },
        "objectUrn" => nil, "registeredAt" => nil, "topSkills" => person[:skills].first(5),
        "connectionsCount" => nil, "followerCount" => nil, "verified" => false, "about" => person[:about],
        "industry" => nil, "currentPosition" => [ current ], "profileTopEducation" => education, "profileActions" => [],
        "profilePicture" => nil, "coverPicture" => nil, "photo" => nil, "profileLocales" => [], "primaryLocale" => nil,
        "multiLocaleHeadline" => [], "services" => nil, "experience" => [ current, *past ], "education" => education,
        "certifications" => [], "projects" => [], "volunteering" => [], "receivedRecommendations" => [],
        "skills" => skills, "publications" => [], "courses" => [], "patents" => [], "honorsAndAwards" => [],
        "languages" => [], "organizations" => [], "causes" => [], "featured" => nil, "composeOptionType" => nil,
        "moreProfiles" => [], "sectionTotals" => { "experience" => past.size + 1, "education" => 1, "skills" => skills.size },
        "hiringCard" => nil, "connectedApps" => [], "givenRecommendations" => [], "interests" => [],
        "originalQuery" => { "query" => url }
      }
    end

    # One position, from and to some months before now; to :present while it goes on. nil for no date.
    def position(title, company, from:, to:)
      { "position" => title, "location" => nil, "employmentType" => "Full-time", "workplaceType" => nil,
        "companyName" => company, "companyUniversalName" => nil, "companyLinkedinUrl" => nil, "companyId" => nil,
        "duration" => nil, "description" => nil, "skills" => nil, "startDate" => month(from),
        "endDate" => to == :present ? { "text" => "Present" } : month(to), "companyLogo" => nil, "geoId" => nil }
    end

    def year(year) = ({ "year" => year, "text" => year.to_s } if year)

    def month(ago)
      return unless ago

      date = now - ago.months
      { "month" => date.strftime("%b"), "year" => date.year, "text" => date.strftime("%b %Y") }
    end
  end
end
