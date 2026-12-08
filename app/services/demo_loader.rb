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
    shopify = company("Shopify", "shopify.com")
    stripe = company("Stripe", "stripe.com")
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
      email("Production Engineer role at Meta", from: address(priya), at: now - 21.days, body: <<~TEXT),
        Hi,

        I'm a recruiter on the Infrastructure team at Meta. Your background running large Ruby and Go
        services caught my eye for a Production Engineer (E5) opening in Menlo Park, hybrid three days
        a week. Base is $185k-$215k plus equity.

        Would you be open to applying? I can refer you directly.

        Priya
      TEXT
      stage: :applied, company: meta,
      role_title: "Production Engineer", role_level: "E5", role_location: "Menlo Park, CA",
      role_remote: "Hybrid, 3 days in office", role_employment_type: :full_time,
      role_compensation: "$185k-$215k base", role_posting_url: "https://www.metacareers.com/jobs/",
      prep_notes: "Read up on their traffic infrastructure. Ask about on-call load.",
      moves: [
        [ :screening, email("Quick chat this week?", from: address(priya), at: now - 17.days, body: <<~TEXT) ],
          Thanks for applying! Could we do a 30 minute call this week to talk through the role and
          your experience? Any afternoon works on my side.

          Priya
        TEXT
        [ :interviewing, email("Next steps: technical interview", from: address(priya), at: now - 9.days, body: <<~TEXT) ]
          Great speaking with you. Marcus, the hiring manager, would like to move you to a 60 minute
          technical interview: systems design with some live troubleshooting. I'll send an invite
          shortly. If that goes well we'd plan a half-day onsite.

          Priya
        TEXT
      ]
    )
    # The owner wrote in the pay Priya confirmed on the phone, which locked it; her last Email
    # quotes another band, so it waits as a Suggested change.
    opp.edit_by_hand!(:role_compensation, "$200k-$215k base, confirmed by phone")
    SuggestedChange.create!(record: opp, field_name: "role_compensation", proposed_value: "$185k-$230k base",
                            email: opp.stage_changes.last.email)
    take_part(opp, priya, :recruiter)
    take_part(opp, marcus, :hiring_manager)
    take_part(opp, marcus, :interviewer)
    interview(opp, kind: :phone_screen, status: :done, at: now - 14.days, minutes: 30, contacts: [ priya ])
    technical = interview(opp, kind: :technical, status: :scheduled, at: (now + 2.days).change(hour: 15), minutes: 60,
                               contacts: [ marcus ], calendar_uid: "demo-meta-tech@meta.com")
    follow_up(opp, :prep, "Prepare for the technical interview with Marcus", due_on: today + 1, interview: technical)
    opp.follow_ups.add_by_hand!(what: "Ask Priya about relocation support", due_on: today + 5)
    interview(opp, kind: :onsite, status: :proposed, contacts: [ marcus ],
                   notes: "Priya mentioned a half-day onsite after the technical round.")

    # Interviewing: Spotify, a reschedule and a panel tomorrow
    opp = opportunity(
      email("Your application to Spotify", from: "no-reply@us.greenhouse-mail.io", at: now - 30.days, body: <<~TEXT),
        Thank you for applying for Staff Software Engineer, Platform at Spotify. Our team will review
        your application and get back to you if there is a match.
      TEXT
      stage: :applied, company: spotify,
      role_title: "Staff Software Engineer, Platform", role_level: "Staff", role_location: "Remote (US)",
      role_remote: "Remote", role_employment_type: :full_time, role_compensation: "Not stated",
      moves: [
        [ :screening, email("Spotify: recruiter screen", from: address(dana), at: now - 20.days, body: <<~TEXT) ],
          Hi! I'm the recruiter for the Platform team. I'd love to set up a 30 minute screen to learn
          more about what you're looking for. Here is my calendar link; pick any slot that suits you.

          Dana
        TEXT
        [ :interviewing, email("Panel interview invitation", from: address(dana), at: now - 6.days, body: <<~TEXT) ]
          Good news: the team would like to invite you to a 90 minute panel with Wei Chen, the hiring
          manager, and Kofi Mensah from Platform. We had pencilled in Monday; Wei has a conflict, so
          could we move it? I'll send the new time once you confirm.

          Dana
        TEXT
      ]
    )
    take_part(opp, dana, :recruiter)
    take_part(opp, wei, :hiring_manager)
    take_part(opp, kofi, :interviewer)
    interview(opp, kind: :phone_screen, status: :done, at: now - 16.days, minutes: 30, contacts: [ dana ])
    interview(opp, kind: :technical, status: :scheduled, at: (now + 1.day).change(hour: 13), minutes: 90,
                   contacts: [ wei, kofi ], notes: "Moved from Monday at their request.")
    coffee = interview(opp, kind: :other, status: :done, at: (now - 1.day).change(hour: 11), minutes: 30,
                            contacts: [ wei ], notes: "Informal coffee chat with the hiring manager.")
    follow_up(opp, :thank_you, "Send Wei a thank-you note for the coffee chat", due_on: today + 1, interview: coffee)

    # Screening: Dell, phone screen in four days
    opp = opportunity(
      email("Applied: Engineering Manager, Data", from: OWNER, at: now - 12.days, direction: :sent,
                                                  to: [ address(ola) ], body: <<~TEXT),
        Hi Ola,

        We met at the Austin data meetup last month. I've just applied for the Engineering Manager,
        Data role on your team and wanted to say hello directly. I've led a team of six data
        engineers for the last three years and would love to talk.

        Thanks!
      TEXT
      stage: :applied, company: dell,
      role_title: "Engineering Manager, Data", role_level: "Manager", role_location: "Austin, TX",
      role_remote: "On site", role_employment_type: :full_time,
      moves: [ [ :screening, email("Re: Engineering Manager, Data", from: address(ola), at: now - 4.days, body: <<~TEXT) ] ]
        Of course I remember! Thanks for reaching out. Let's do a 45 minute phone screen next week;
        I've sent an invite. Looking forward to it.

        Ola
      TEXT
    )
    take_part(opp, ola, :hiring_manager)
    interview(opp, kind: :phone_screen, status: :scheduled, at: (now + 4.days).change(hour: 10), minutes: 45,
                   contacts: [ ola ])

    # Offer: Capital One
    opp = opportunity(
      email("Capital One application received", from: "careers@capitalone.com", at: now - 45.days, body: <<~TEXT),
        We've received your application for Principal Engineer, Payments. A recruiter will be in
        touch if your experience matches what the team is looking for.
      TEXT
      stage: :applied, company: capital_one,
      role_title: "Principal Engineer, Payments", role_level: "Principal", role_location: "McLean, VA",
      role_remote: "Hybrid", role_employment_type: :full_time, role_compensation: "$210k base + bonus",
      offer_note: "Verbal: $215k base, 15% bonus, start in January. Written offer by Friday.",
      moves: [
        [ :interviewing, email("Interview loop scheduling", from: address(greta), at: now - 30.days, body: <<~TEXT) ],
          Hi, the Payments team would like to bring you in for a four hour interview loop: architecture,
          coding, a leadership conversation and lunch with the team. Which days work over the next two
          weeks?

          Greta
        TEXT
        [ :offer, email("Great news from Capital One", from: address(greta), at: now - 3.days, body: <<~TEXT) ]
          I'm delighted to say the team wants to make you an offer! As we discussed on the phone: $215k
          base, a 15% target bonus, and a start date in January. The written offer will follow by
          Friday. Please let me know by then if you have any questions.

          Greta
        TEXT
      ]
    )
    take_part(opp, greta, :recruiter)
    flag_stage_change(opp.stage_changes.last, reason: :offer_or_final_stage)
    follow_up(opp, :deadline, "Answer the written offer", due_on: today + 3, email: opp.stage_changes.last.email)
    interview(opp, kind: :onsite, status: :done, at: now - 20.days, minutes: 240, contacts: [ greta ])

    # Applied via an Agency, Company not yet disclosed
    opp = opportunity(
      email("Contract role with a fintech client", from: address(sam), at: now - 8.days, body: <<~TEXT),
        Hello,

        I'm working with a mid-size fintech in Boston that needs a Senior Ruby Developer, contract to
        hire, fully remote, at $95/hr. I can't share the client's name until you're happy for me to
        submit you. Interested?

        Sam Patel, Harborline Talent
      TEXT
      stage: :prospect, agency: harbor,
      role_title: "Senior Ruby Developer", role_employment_type: :contract_to_hire,
      role_compensation: "$95/hr", role_remote: "Remote",
      role_other_details: "Client is a mid-size fintech in Boston, name not yet given.",
      moves: [ [ :applied, email("Re: Contract role with a fintech client", from: address(sam), at: now - 6.days, body: <<~TEXT) ] ]
        Thanks for the go-ahead. I've submitted your profile to the client today and will let you
        know as soon as I hear back.

        Sam
      TEXT
    )
    take_part(opp, sam, :recruiter)

    # Applied directly
    opp = opportunity(
      email("Thanks for applying to Twilio", from: "no-reply@us.greenhouse-mail.io", at: now - 10.days, body: <<~TEXT),
        Thanks for your interest in Backend Engineer, Billing at Twilio. Rafael Duarte from our
        recruiting team is reviewing your application.
      TEXT
      stage: :applied, company: twilio, role_title: "Backend Engineer, Billing", role_location: "Denver, CO",
      role_employment_type: :full_time
    )
    take_part(opp, rafael, :recruiter)

    opportunity(
      email("Application confirmation: Platform Engineer", from: "no-reply@hire.lever.co", at: now - 2.days, body: <<~TEXT),
        Datadog has received your application for Platform Engineer (Remote). We review every
        application and will be in touch about next steps.
      TEXT
      stage: :applied, company: datadog, role_title: "Platform Engineer", role_remote: "Remote",
      role_employment_type: :full_time
    )

    # Prospects: outreach not yet acted on
    opp = opportunity(
      email("Duolingo is hiring, would love to chat", from: address(june), at: now - 1.day, body: <<~TEXT),
        Hi there! We're growing the mobile platform team at Duolingo and I think your experience would
        be a great fit for our Lead Engineer opening. It's remote within the US or Canada. Would you
        be up for a quick chat?

        June
      TEXT
      stage: :prospect, company: duolingo, role_title: "Lead Engineer, Mobile Platform", role_remote: "Remote (US/Canada)"
    )
    take_part(opp, june, :recruiter)

    opp = opportunity(
      email("Director of Engineering search", from: address(theo), at: now - 3.days, body: <<~TEXT),
        I'm running a Director of Engineering search for a consumer health client, about 80 engineers
        across three product groups. Your name came up twice. Open to a confidential conversation?

        Theo Grant, Keystone Search
      TEXT
      stage: :prospect, agency: keystone, role_title: "Director of Engineering", role_level: "Director",
      role_other_details: "Consumer health app, about 80 engineers."
    )
    # Keystone named the client in a second Email: a Company known only by name, with no domain.
    opp.emails << email("Re: Director of Engineering search", from: address(theo), at: now - 1.day, body: <<~TEXT)
      Following up: the client has agreed I can share their name. It's Calm, the meditation and sleep
      app. Happy to tell you more about the team on a call.

      Theo
    TEXT
    opp.update!(company: company("Calm"))
    take_part(opp, theo, :recruiter)
    follow_up(opp, :reply_owed, "Tell Theo whether to go ahead with the Director search", due_on: today - 1,
                                                                                       email: opp.emails.first)

    # Ghosted: GitLab went quiet after the screen
    opp = opportunity(
      email("GitLab: let's talk", from: address(hana), at: now - 50.days, body: <<~TEXT),
        Hi! I came across your profile and think you'd be a strong fit for our Senior Full-stack
        Engineer opening. GitLab is all-remote. Would you like to apply?

        Hana
      TEXT
      stage: :applied, company: gitlab, role_title: "Senior Full-stack Engineer", role_remote: "Remote",
      moves: [ [ :screening, email("Screen scheduled", from: address(hana), at: now - 44.days, body: <<~TEXT) ] ]
        Your 30 minute screen is booked. Speak soon!

        Hana
      TEXT
    )
    take_part(opp, hana, :recruiter)
    interview(opp, kind: :phone_screen, status: :done, at: now - 40.days, minutes: 30, contacts: [ hana ])
    flag_stage_change(StageChanges.ghost!(opp, at: now - 26.days), reason: :quiet_period)

    # Shopify: the owner applied, then a recruiter wrote about the same opening. The tracker merged
    # the two on its own, and Flagged it.
    noor = contact("Noor Haddad", "noor.haddad@shopify.com", employer: shopify)
    applied = opportunity(
      email("Thanks for applying to Shopify", from: "no-reply@ashbyhq.com", at: now - 15.days, body: <<~TEXT),
        Thanks for applying for Senior Backend Developer. We're reviewing applications and will be in
        touch about next steps.
      TEXT
      stage: :applied, company: shopify, role_title: "Senior Backend Developer", role_remote: "Remote (Americas)",
      role_employment_type: :full_time
    )
    outreach = email("Sr. Backend Developer at Shopify", from: address(noor), at: now - 5.days, body: <<~TEXT)
      Hi! I recruit for Shopify's Checkout team. We have a Sr. Backend Developer opening, remote in
      the Americas, with a base of $170k-$190k CAD equivalent. Would you like to chat?

      Noor
    TEXT
    from_recruiter = opportunity(outreach, stage: :prospect, company: shopify, role_title: "Sr. Backend Developer",
                                           role_compensation: "$170k-$190k base")
    take_part(from_recruiter, noor, :recruiter)
    AutomaticMerge.merge_if_sure!(applied, from_recruiter, revealed: false, email: outreach) or
      raise "the Shopify pair should merge automatically"

    # Stripe: an application and a recruiter's outreach with similar Role titles, which may be two
    # real openings, so the tracker only suggests merging them.
    lena = contact("Lena Vogel", "lvogel@stripe.com", employer: stripe)
    applied = opportunity(
      email("Your Stripe application", from: "no-reply@us.greenhouse-mail.io", at: now - 18.days, body: <<~TEXT),
        Thanks for applying for Software Engineer, Payments at Stripe. We'll be in touch if your
        background is a match for the team.
      TEXT
      stage: :applied, company: stripe, role_title: "Software Engineer, Payments", role_location: "Seattle, WA",
      role_employment_type: :full_time
    )
    outreach = email("Senior Software Engineer, Payments", from: address(lena), at: now - 2.days, body: <<~TEXT)
      Hi, I lead recruiting for Payments infrastructure at Stripe. We're hiring a Senior Software
      Engineer in Seattle or remote, and your work on payment ledgers stood out. Open to a call?

      Lena
    TEXT
    from_recruiter = opportunity(outreach, stage: :prospect, company: stripe,
                                           role_title: "Senior Software Engineer, Payments")
    take_part(from_recruiter, lena, :recruiter)
    MergeSuggestion.suggest!(applied, from_recruiter, reason: :similar_role, email: outreach)

    # Final Stages
    opportunity(
      email("Riot Games application", from: "no-reply@ashbyhq.com", at: now - 40.days, body: <<~TEXT),
        Thanks for applying for Senior Gameplay Engineer at Riot Games. We'll review your application
        and reach out if there's a fit.
      TEXT
      stage: :applied, company: riot, role_title: "Senior Gameplay Engineer",
      moves: [ [ :rejected, email("Update on your Riot Games application", from: "no-reply@ashbyhq.com",
                                  at: now - 25.days, body: <<~TEXT) ] ]
        Thank you for your interest in Senior Gameplay Engineer. After careful review we've decided to
        move forward with other candidates whose experience more closely matches the role.
      TEXT
    )

    opp = opportunity(
      email("Fractional CTO opportunity", from: address(theo), at: now - 35.days, body: <<~TEXT),
        A seed-stage client is after a fractional CTO, two days a week for six months. Any interest?

        Theo
      TEXT
      stage: :prospect, agency: keystone, role_title: "Fractional CTO", role_employment_type: :contract,
      moves: [ [ :withdrawn, email("Re: Fractional CTO opportunity", from: OWNER, at: now - 33.days, direction: :sent,
                                   to: [ address(theo) ], body: <<~TEXT) ] ]
        Thanks Theo, I appreciate you thinking of me, but I'm only looking at full-time roles right
        now. Happy to stay in touch.
      TEXT
    )
    take_part(opp, theo, :recruiter)

    # Filtered emails: stopped by the cheap rules before the LLM, so only their headers are kept.
    filtered("Your weekly deals are here", from: "deals@shopsmart.example", at: now - 2.days, rule: "noise_list")
    filtered("Last chance: 40% off", from: "deals@shopsmart.example", at: now - 9.days, rule: "noise_list")
    filtered("This week in Ruby", from: "digest@devweekly.example", at: now - 4.days, rule: "no_match")
    filtered("This week in Ruby", from: "digest@devweekly.example", at: now - 11.days, rule: "no_match")
    filtered("Your class booking is confirmed", from: "noreply@cityfitness.example", at: now - 6.days, rule: "no_match")

    # Lookalikes: checked, relevant to nothing
    email("30 new jobs for Backend Engineer", from: "jobalerts-noreply@jobs.example", at: now - 1.day,
          relevant: false, relevance_reason: "Job alert, not written to the owner", body: <<~TEXT)
      Backend Engineer jobs near you: 30 new matches this week. See all jobs.
    TEXT
  end

  # The browser gives a zone such as America/Chicago; Settings keeps one of Rails' names. Rails
  # names only some zones, so one it doesn't (America/Boise) gets a named zone whose clock reads
  # the same all year (Mountain Time), else one that reads the same now.
  def setting_zone_name
    named = ActiveSupport::TimeZone.all
    named.find { _1 == @zone }&.name ||
      named.find { _1.tzinfo.name == @zone.tzinfo.name }&.name ||
      named.find { |zone| year_of_months.all? { _1.in_time_zone(zone).utc_offset == _1.in_time_zone(@zone).utc_offset } }&.name ||
      named.find { now.in_time_zone(_1).utc_offset == now.utc_offset }.name
  end

  def year_of_months
    (0..11).map { now.beginning_of_year + _1.months + 14.days }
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
    # Connected, with its Backfill read and its Filtered senders already skimmed.
    @inbox ||= Inbox.create!(provider: :fastmail, address: OWNER, status: :connected, backfill_from: now - 2.months,
                             backfilled_at: now, filtered_senders_prompted_at: now)
  end

  def next_message_id(from)
    @count = (@count || 0) + 1
    "<demo-#{@count}@#{from.split('@').last}>"
  end

  # Where an Email sits in the made-up Inbox. Each one starts its own thread.
  def location(message_id)
    @uid = (@uid || 0) + 1
    { inbox:, mailbox: "INBOX", uidvalidity: 1, uid: @uid, thread_key: message_id }
  end

  # An Email in the made-up Inbox with its text stored. Incoming ones are checked and relevant
  # unless told otherwise; the owner's sent ones wait unprocessed, as sent mail does.
  def email(subject, from:, at:, body:, direction: :incoming, to: [ OWNER ], relevant: true, relevance_reason: nil)
    message_id = next_message_id(from)
    sent = direction == :sent
    Email.create!(
      **location(message_id), message_id:, subject:, from_address: from, to_addresses: to, sent_at: at, direction:,
      processing_state: sent ? :unprocessed : :checked, relevant: sent ? nil : relevant, relevance_reason:,
      raw_source: Mail.new(from:, to:, subject:, date: at, message_id:, body:).to_s
    )
  end

  # A Filtered email: headers and the rule that stopped it, never a body.
  def filtered(subject, from:, at:, rule:)
    message_id = next_message_id(from)
    Email.create!(**location(message_id), message_id:, subject:, from_address: from, to_addresses: [ OWNER ], sent_at: at,
                                          direction: :incoming, processing_state: :filtered, prefilter_rule: rule)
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

  # A Flag on a Stage change for the owner to check, as the app makes them.
  def flag_stage_change(change, reason:)
    Flag.create!(record: change.opportunity, change_kind: :stage, field_name: "stage", reason:, email: change.email,
                 before_value: change.from_stage, after_value: change.to_stage)
  end

  def today
    now.to_date
  end

  def follow_up(opportunity, kind, what, due_on:, email: nil, interview: nil)
    opportunity.follow_ups.create!(kind:, what:, due_on:, email:, interview:, source: email ? :email : :interview)
  end

  def take_part(opportunity, contact, part)
    Participant.create!(opportunity:, contact:, part:)
  end

  def interview(opportunity, kind:, status:, at: nil, minutes: nil, contacts: [], **rest)
    Interview.create!(opportunity:, kind:, status:, starts_at: at, duration_minutes: minutes,
                      time_zone: at && @zone.tzinfo.name, contacts:, **rest)
  end
end
