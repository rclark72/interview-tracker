# Loads the Demo: a made-up job search for trying the tracker, behind "Try it with demo data" and
# `bin/rails db:seed` (onboarding spec, section 8). Expects an empty tracker.
#
# Stages move through the same rules the app uses, so each Opportunity carries a believable
# history of Stage changes, mostly caused by Emails. Times are relative to when it is loaded, in
# the owner's time zone, so the coming week always has Interviews in it.
class DemoLoader
  OWNER = "owner@home.example"

  def self.call(time_zone:, now: Time.current)
    new(time_zone:, now:).call
  end

  def initialize(time_zone:, now:)
    @zone = ActiveSupport::TimeZone[time_zone] or raise ArgumentError, "#{time_zone} is not a known time zone"
    @now = now.in_time_zone(@zone).change(min: 0)
  end

  def call
    ActiveRecord::Base.transaction do
      Setting.current.update!(time_zone: setting_zone_name)
      load_pipeline
    end
  end

  private

  attr_reader :now

  def load_pipeline
    # Companies and Agencies
    meta = company("Meta", "meta.com", "fb.com", notes: "Friend from the old team works on Infra there.")
    spotify = company("Spotify", "spotify.com")
    dell = company("Dell Technologies", "dell.com")
    capital_one = company("Capital One", "capitalone.com")
    twilio = company("Twilio", "twilio.com")
    duolingo = company("Duolingo", "duolingo.com")
    riot = company("Riot Games", "riotgames.com")
    datadog = company("Datadog", "datadoghq.com")
    gitlab = company("GitLab", "gitlab.com", notes: "All-remote, async culture.")
    harbor = agency("Harborline Talent", "harborlinetalent.example")
    keystone = agency("Keystone Search", "keystonesearch.example")

    # Contacts
    priya = contact("Priya Raman", "priya.raman@meta.com", employer: meta)
    marcus = contact("Marcus Bell", "mbell@fb.com", employer: meta)
    dana = contact("Dana Ortiz", "dana.ortiz@spotify.com", employer: spotify)
    wei = contact("Wei Chen", "weichen@spotify.com", employer: spotify)
    ola = contact("Ola Nwosu", "ola.nwosu@dell.com", "ola.nwosu@gmail.com", employer: dell)
    greta = contact("Greta Lindqvist", "greta.lindqvist@capitalone.com", employer: capital_one)
    sam = contact("Sam Patel", "sam@harborlinetalent.example", employer: harbor)
    rafael = contact("Rafael Duarte", "rduarte@twilio.com", employer: twilio)
    june = contact("June Park", "junepark@duolingo.com", employer: duolingo)
    theo = contact("Theo Grant", "theo@keystonesearch.example", employer: keystone)
    hana = contact("Hana Ito", "hana.ito@gitlab.com", employer: gitlab)
    kofi = contact("Kofi Mensah", employer: spotify) # known by name only, from an interview invite

    # Interviewing: Meta, technical round later this week, onsite proposed
    opp = opportunity(
      email("Production Engineer role at Meta", from: address(priya), at: now - 21.days),
      stage: :applied, company: meta,
      role_title: "Production Engineer", role_level: "E5", role_location: "Menlo Park, CA",
      role_remote: "Hybrid, 3 days in office", role_employment_type: :full_time,
      role_compensation: "$185k-$215k base", role_posting_url: "https://www.metacareers.com/jobs/",
      prep_notes: "Read up on their routing service. Ask about on-call load.",
      moves: [
        [ :screening, email("Quick chat this week?", from: address(priya), at: now - 17.days) ],
        [ :interviewing, email("Next steps: technical interview", from: address(priya), at: now - 9.days) ]
      ]
    )
    take_part(opp, priya, :recruiter)
    take_part(opp, marcus, :hiring_manager)
    take_part(opp, marcus, :interviewer)
    interview(opp, kind: :phone_screen, status: :done, at: now - 14.days, minutes: 30, contacts: [ priya ])
    interview(opp, kind: :technical, status: :scheduled, at: (now + 2.days).change(hour: 15), minutes: 60,
                   contacts: [ marcus ], calendar_uid: "demo-meta-tech@meta.com")
    interview(opp, kind: :onsite, status: :proposed, contacts: [ marcus ],
                   notes: "Priya mentioned a half-day onsite after the technical round.")

    # Interviewing: Spotify, a reschedule and a panel tomorrow
    opp = opportunity(
      email("Your application to Spotify", from: "no-reply@us.greenhouse-mail.io", at: now - 30.days),
      stage: :applied, company: spotify,
      role_title: "Staff Software Engineer, Platform", role_level: "Staff", role_location: "Remote (US)",
      role_remote: "Remote", role_employment_type: :full_time, role_compensation: "Not stated",
      moves: [
        [ :screening, email("Spotify: recruiter screen", from: address(dana), at: now - 20.days) ],
        [ :interviewing, email("Panel interview invitation", from: address(dana), at: now - 6.days) ]
      ]
    )
    take_part(opp, dana, :recruiter)
    take_part(opp, wei, :hiring_manager)
    take_part(opp, kofi, :interviewer)
    interview(opp, kind: :phone_screen, status: :done, at: now - 16.days, minutes: 30, contacts: [ dana ])
    interview(opp, kind: :technical, status: :scheduled, at: (now + 1.day).change(hour: 13), minutes: 90,
                   contacts: [ wei, kofi ], notes: "Moved from Monday at their request.")

    # Screening: Dell, phone screen in four days
    opp = opportunity(
      email("Applied: Engineering Manager, Data", from: OWNER, at: now - 12.days, direction: :sent, to: [ address(ola) ]),
      stage: :applied, company: dell,
      role_title: "Engineering Manager, Data", role_level: "Manager", role_location: "Austin, TX",
      role_remote: "On site", role_employment_type: :full_time,
      moves: [ [ :screening, email("Re: Engineering Manager, Data", from: address(ola), at: now - 4.days) ] ]
    )
    take_part(opp, ola, :hiring_manager)
    interview(opp, kind: :phone_screen, status: :scheduled, at: (now + 4.days).change(hour: 10), minutes: 45,
                   contacts: [ ola ])

    # Offer: Capital One
    opp = opportunity(
      email("Capital One application received", from: "careers@capitalone.com", at: now - 45.days),
      stage: :applied, company: capital_one,
      role_title: "Principal Engineer, Payments", role_level: "Principal", role_location: "McLean, VA",
      role_remote: "Hybrid", role_employment_type: :full_time, role_compensation: "$210k base + bonus",
      offer_note: "Verbal: $215k base, 15% bonus, start in January. Written offer by Friday.",
      moves: [
        [ :interviewing, email("Interview loop scheduling", from: address(greta), at: now - 30.days) ],
        [ :offer, email("Great news from Capital One", from: address(greta), at: now - 3.days) ]
      ]
    )
    take_part(opp, greta, :recruiter)
    interview(opp, kind: :onsite, status: :done, at: now - 20.days, minutes: 240,
                   contacts: [ greta ])

    # Applied via an Agency, Company not yet disclosed
    opp = opportunity(
      email("Contract role with a fintech client", from: address(sam), at: now - 8.days),
      stage: :prospect, agency: harbor,
      role_title: "Senior Ruby Developer", role_employment_type: :contract_to_hire,
      role_compensation: "$95/hr", role_remote: "Remote",
      role_other_details: "Client is a mid-size fintech in Boston, name not yet given.",
      moves: [ [ :applied, email("Re: Contract role with a fintech client", from: address(sam), at: now - 6.days) ] ]
    )
    take_part(opp, sam, :recruiter)

    # Applied directly
    opp = opportunity(
      email("Thanks for applying to Twilio", from: "no-reply@us.greenhouse-mail.io", at: now - 10.days),
      stage: :applied, company: twilio, role_title: "Backend Engineer, Billing", role_location: "Denver, CO",
      role_employment_type: :full_time
    )
    take_part(opp, rafael, :recruiter)

    opportunity(
      email("Application confirmation: Platform Engineer", from: "no-reply@hire.lever.co", at: now - 2.days),
      stage: :applied, company: datadog, role_title: "Platform Engineer", role_remote: "Remote",
      role_employment_type: :full_time
    )

    # Prospects: outreach not yet acted on
    opp = opportunity(
      email("Duolingo is hiring, would love to chat", from: address(june), at: now - 1.day),
      stage: :prospect, company: duolingo, role_title: "Lead Engineer, Mobile Platform", role_remote: "Remote (US/Canada)"
    )
    take_part(opp, june, :recruiter)

    opp = opportunity(
      email("Director of Engineering search", from: address(theo), at: now - 3.days),
      stage: :prospect, agency: keystone, role_title: "Director of Engineering", role_level: "Director",
      role_other_details: "Client is a Series B healthtech, about 80 engineers."
    )
    take_part(opp, theo, :recruiter)

    # Ghosted: GitLab went quiet after the screen
    opp = opportunity(
      email("GitLab: let's talk", from: address(hana), at: now - 50.days),
      stage: :applied, company: gitlab, role_title: "Senior Full-stack Engineer", role_remote: "Remote",
      moves: [ [ :screening, email("Screen scheduled", from: address(hana), at: now - 44.days) ] ]
    )
    take_part(opp, hana, :recruiter)
    interview(opp, kind: :phone_screen, status: :done, at: now - 40.days, minutes: 30, contacts: [ hana ])
    StageChanges.ghost!(opp, at: now - 26.days)

    # Final Stages
    opportunity(
      email("Riot Games application", from: "no-reply@ashbyhq.com", at: now - 40.days),
      stage: :applied, company: riot, role_title: "Senior Gameplay Engineer",
      moves: [ [ :rejected, email("Update on your Riot Games application", from: "no-reply@ashbyhq.com", at: now - 25.days) ] ]
    )

    opp = opportunity(
      email("Fractional CTO opportunity", from: address(theo), at: now - 35.days),
      stage: :prospect, agency: keystone, role_title: "Fractional CTO", role_employment_type: :contract,
      moves: [ [ :withdrawn, email("Re: Fractional CTO opportunity", from: OWNER, at: now - 33.days,
                                   direction: :sent, to: [ address(theo) ]) ] ]
    )
    take_part(opp, theo, :recruiter)

    # Lookalikes: checked, relevant to nothing
    Email.create!(**location("<seed-alert-1@linkedin.example>"),
                  message_id: "<seed-alert-1@linkedin.example>", from_address: "jobalerts-noreply@linkedin.example",
                  subject: "30 new jobs for Backend Engineer", sent_at: now - 1.day, direction: :incoming,
                  processing_state: :checked, relevant: false, relevance_reason: "Job alert, not written to the owner")
  end

  # The browser gives a zone such as America/Chicago; Settings keeps Rails' name for it.
  def setting_zone_name
    ActiveSupport::TimeZone::MAPPING.key(@zone.tzinfo.name) || @zone.name
  end

  def company(name, *domains, notes: nil)
    Company.new(name:, notes:, without_profile_lookup: true).tap { |company| domains.each { company.add_domain(_1) } }.tap(&:save!)
  end

  def agency(name, *domains)
    Agency.new(name:).tap { |agency| domains.each { agency.add_domain(_1) } }.tap(&:save!)
  end

  def contact(name, *addresses, employer: nil)
    Contact.new(name:, employer:).tap { |contact| addresses.each { contact.add_address(_1) } }.tap(&:save!)
  end

  def address(contact)
    contact.addresses.first.address
  end

  def inbox
    @inbox ||= Inbox.create!(provider: :fastmail, address: OWNER, status: :connected)
  end

  # Where an Email sits in the made-up Inbox. Each one starts its own thread.
  def location(message_id)
    @uid = (@uid || 0) + 1
    { inbox:, mailbox: "INBOX", uidvalidity: 1, uid: @uid, thread_key: message_id }
  end

  def email(subject, from:, at:, direction: :incoming, to: [ OWNER ])
    @count = (@count || 0) + 1
    message_id = "<demo-#{@count}@#{from.split('@').last}>"
    Email.create!(
      **location(message_id), message_id:, subject:, from_address: from,
      to_addresses: to, sent_at: at, direction:, processing_state: direction == :sent ? :unprocessed : :checked,
      relevant: direction == :sent ? nil : true
    )
  end

  # Starts an Opportunity from its first Email, then applies each later [stage, email] in turn.
  def opportunity(first_email, stage:, moves: [], **attributes)
    Opportunity.start!(stage:, cause: :email, email: first_email, at: first_email.sent_at, **attributes).tap do |opp|
      opp.emails << first_email
      moves.each do |to, mail|
        opp.emails << mail
        StageChanges.read_from_email(opp, to, email: mail)
      end
    end
  end

  def take_part(opportunity, contact, part)
    Participant.create!(opportunity:, contact:, part:)
  end

  def interview(opportunity, kind:, status:, at: nil, minutes: nil, contacts: [], **rest)
    Interview.create!(opportunity:, kind:, status:, starts_at: at, duration_minutes: minutes,
                      time_zone: at && @zone.tzinfo.name, contacts:, **rest)
  end
end
