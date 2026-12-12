# Loads the Demo's data: a made-up job search for trying the tracker, behind "Try it with demo
# data" and `bin/rails db:seed` (onboarding spec, section 8). Expects an empty tracker. Starting,
# resetting and leaving the Demo, and its time zone in Settings, are Demo's.
#
# Stages move through the same rules the app uses, so each Opportunity carries a believable
# history of Stage changes, mostly caused by Emails. Times are relative to when it is loaded, in
# the owner's time zone, so the coming week always has Interviews in it.
#
# Each Opportunity has its own method below, which makes its Company, its Contacts and its
# Emails; only Keystone Search and its recruiter take part in two. Last, the people on its
# Interviews get their invented Contact profiles and Interviewer briefs, and the owner an Owner
# profile (DemoLoader::ProfilesAndBriefs).
#
# The job seeker is the tracker's author, Robert Clark, with his real address and career: the
# recruiters write to him about his own work. The Companies are real but the search is made up;
# none of it is a search he is really running.
class DemoLoader
  OWNER = "rob@rclark.io"
  OWNER_NAME = "Robert Clark"

  def self.call(time_zone:, now: Time.current)
    new(time_zone:, now:).call
  end

  def initialize(time_zone:, now:)
    @zone = ActiveSupport::TimeZone[time_zone] or raise ArgumentError, "#{time_zone} is not a known time zone"
    @zone_name = @zone.tzinfo.name
    @now = now.in_time_zone(@zone).change(min: 0)
  end

  def call
    ActiveRecord::Base.transaction do
      load_pipeline
    end
  end

  private

  attr_reader :now

  def load_pipeline
    meta_production_engineer
    spotify_platform_engineer
    dell_data_manager
    capital_one_offer
    harborline_contract
    twilio_billing
    datadog_platform
    duolingo_outreach
    keystone_director_search
    gitlab_gone_quiet
    shopify_automatic_merge
    stripe_merge_suggestion
    riot_rejection
    keystone_fractional_cto
    filtered_emails
    lookalike
    apply_rules
    ProfilesAndBriefs.new(now:).call
  end

  # Interviewing: a technical round later this week, an onsite proposed, and a Suggested change
  # waiting on the pay the owner Locked. Marcus wrote from fb.com, which started a Company called
  # Facebook; the owner renamed it to Meta, so the tracker merged the two on its own, with a Flag.
  def meta_production_engineer
    meta = company("Meta", "meta.com")
    priya = contact("Priya Raman", "priya.raman@meta.com", employer: meta)
    facebook = company("Facebook", "fb.com")
    marcus = contact("Marcus Bell", "mbell@fb.com", employer: facebook)
    facebook.rename_by_hand!("Meta") or raise "renaming Facebook to Meta should merge the two"
    marcus.reload
    next_steps = email("Next steps: technical interview", from: priya, at: now - 9.days, body: <<~TEXT)
      Great speaking with you. Marcus, the hiring manager, would like to move you to a 60 minute
      technical interview: systems design with some live troubleshooting. I'll send an invite
      shortly. If that goes well we'd plan a half-day onsite.

      Priya
    TEXT

    opp = opportunity(
      email("Production Engineer role at Meta", from: priya, at: now - 21.days, body: <<~TEXT),
        Hi Rob,

        I'm a recruiter on the Infrastructure team at Meta. Your work at TriumphPay, cutting bad
        invoice extractions by 40%+ across millions of PDF pages a month, caught my eye for a
        Production Engineer (E5) opening in Menlo Park, hybrid three days a week. Base is
        $185k-$215k plus equity.

        Would you be open to applying? I can refer you directly.

        Priya
      TEXT
      stage: :applied, company: meta, notes: "Friend from the CoverMyMeds days works on Infra there. Lead with the TriumphPay " \
                                    "extraction story (40%+ fewer bad fields) and the Kubernetes move at HaulHub. " \
                                    "Ask about on-call load.",
      role: { title: "Production Engineer", level: "E5", location: "Menlo Park, CA", remote: "Hybrid, 3 days in office",
              employment_type: :full_time, compensation: "$185k-$215k base", posting_url: "https://www.metacareers.com/jobs/" },
      moves: {
        screening: email("Quick chat this week?", from: priya, at: now - 17.days, body: <<~TEXT),
          Thanks for applying! Could we do a 30 minute call this week to talk through the role and
          your experience? Any afternoon works on my side.

          Priya
        TEXT
        interviewing: next_steps
      }
    )
    # The owner wrote in the pay Priya confirmed on the phone, which locked it; her last Email
    # quotes another band, so it waits as a Suggested change.
    opp.edit_by_hand!(:role_compensation, "$200k-$215k base, confirmed by phone")
    SuggestedChange.create!(record: opp, field_name: "role_compensation", proposed_value: "$185k-$230k base",
                            email: next_steps)
    take_part(opp, priya => :recruiter, marcus => %i[hiring_manager interviewer])
    interview(opp, kind: :phone_screen, status: :done, at: now - 14.days, minutes: 30, contacts: [ priya ])
    interview(opp, kind: :technical, status: :scheduled, at: (now + 2.days).change(hour: 15), minutes: 60,
                   contacts: [ marcus ], calendar_uid: "demo-meta-tech@meta.com")
    opp.follow_ups.add_by_hand!(what: "Ask Priya about relocation support", due_on: today + 5)
    interview(opp, kind: :onsite, status: :proposed, contacts: [ marcus ],
                   notes: "Priya mentioned a half-day onsite after the technical round.")
  end

  # Interviewing: a reschedule, a panel tomorrow and a coffee chat yesterday.
  def spotify_platform_engineer
    spotify = company("Spotify", "spotify.com")
    dana = contact("Dana Ortiz", "dana.ortiz@spotify.com", employer: spotify)
    wei = contact("Wei Chen", "weichen@spotify.com", employer: spotify)
    kofi = contact("Kofi Mensah", employer: spotify) # known by name only, from an interview invite

    opp = opportunity(
      email("Your application to Spotify", from: "no-reply@hirepath.example", at: now - 30.days, body: <<~TEXT),
        Thank you for applying for Staff Software Engineer, Platform at Spotify. Our team will review
        your application and get back to you if there is a match.
      TEXT
      stage: :applied, company: spotify,
      role: { title: "Staff Software Engineer, Platform", level: "Staff", location: "Remote (US)", remote: "Remote",
              employment_type: :full_time, compensation: "Not stated" },
      moves: {
        screening: email("Spotify: recruiter screen", from: dana, at: now - 20.days, body: <<~TEXT),
          Hi Rob! I'm the recruiter for the Platform team. I'd love to set up a 30 minute screen to learn
          more about what you're looking for. Here is my calendar link; pick any slot that suits you.

          Dana
        TEXT
        interviewing: email("Panel interview invitation", from: dana, at: now - 6.days, body: <<~TEXT)
          Good news: the team would like to invite you to a 90 minute panel with Wei Chen, the hiring
          manager, and Kofi Mensah from Platform. We had pencilled in Monday; Wei has a conflict, so
          could we move it? I'll send the new time once you confirm.

          Dana
        TEXT
      }
    )
    take_part(opp, dana => :recruiter, wei => :hiring_manager, kofi => :interviewer)
    interview(opp, kind: :phone_screen, status: :done, at: now - 16.days, minutes: 30, contacts: [ dana ])
    interview(opp, kind: :technical, status: :scheduled, at: (now + 1.day).change(hour: 13), minutes: 90,
                   contacts: [ wei, kofi ], notes: "Moved from Monday at their request.")
    interview(opp, kind: :other, status: :done, at: (now - 1.day).change(hour: 11), minutes: 30,
                   contacts: [ wei ], notes: "Informal coffee chat with the hiring manager.")
    kofi_writes(opp, spotify)
  end

  # Kofi, known by name only, then wrote from his own address: the same full name at the same
  # Company, so the tracker merged the two Contacts on its own, with a Flag.
  def kofi_writes(opportunity, spotify)
    with_address = contact("Kofi Mensah", "kofi.mensah@spotify.com", employer: spotify)
    mail = email("Before tomorrow's panel", from: with_address, at: now - 1.day, body: <<~TEXT)
      Hi Rob, I'm on your panel tomorrow. We'll spend most of it on a platform design problem, so
      bring questions about how our teams ship to the fleet.

      Kofi
    TEXT
    opportunity.emails << mail
    AutomaticContactMerge.merge_same_name!(with_address, email: mail)
    with_address.reload.merged_into_id or raise "Kofi with an address should merge into Kofi known by name"
  end

  # Screening: the owner wrote to the hiring manager, with a phone screen in four days.
  def dell_data_manager
    dell = company("Dell Technologies", "dell.com")
    ola = contact("Ola Nwosu", "ola.nwosu@dell.com", "ola.nwosu@gmail.com", employer: dell)

    opp = opportunity(
      email("Applied: Engineering Manager, Data", from: OWNER, to: ola, at: now - 12.days, direction: :sent, body: <<~TEXT),
        Hi Ola,

        We met at the Austin data meetup last month. I've just applied for the Engineering Manager,
        Data role on your team and wanted to say hello directly. I led a distributed team of 15+
        engineers at HaulHub, managed a team that tripled in size at CoverMyMeds, and most recently
        rebuilt an ML-backed document pipeline at TriumphPay. I'd love to talk.

        Thanks!
        Rob
      TEXT
      stage: :applied, company: dell,
      role: { title: "Engineering Manager, Data", level: "Manager", location: "Austin, TX", remote: "On site",
              employment_type: :full_time },
      moves: { screening: email("Re: Engineering Manager, Data", from: ola, at: now - 4.days, body: <<~TEXT) }
        Rob, of course I remember! Thanks for reaching out. Let's do a 45 minute phone screen next week;
        I've sent an invite. Looking forward to it.

        Ola
      TEXT
    )
    take_part(opp, ola => :hiring_manager)
    interview(opp, kind: :phone_screen, status: :scheduled, at: (now + 4.days).change(hour: 10), minutes: 45,
                   contacts: [ ola ])
  end

  # Offer, Flagged, with a Deadline to answer it.
  def capital_one_offer
    capital_one = company("Capital One", "capitalone.com")
    greta = contact("Greta Lindqvist", "greta.lindqvist@capitalone.com", employer: capital_one)
    offer = email("Great news from Capital One", from: greta, at: now - 3.days, body: <<~TEXT)
      Rob, I'm delighted to say the team wants to make you an offer! As we discussed on the phone: $215k
      base, a 15% target bonus, and a start date in January. The written offer will follow by
      Friday. Please let me know by then if you have any questions.

      Greta
    TEXT

    opp = opportunity(
      email("Capital One application received", from: "no-reply@applyflow.example", at: now - 45.days, body: <<~TEXT),
        We've received your application for Principal Engineer, Payments. A recruiter will be in
        touch if your experience matches what the team is looking for.
      TEXT
      stage: :applied, company: capital_one,
      offer_note: "Verbal: $215k base, 15% bonus, start in January. Written offer by Friday.",
      role: { title: "Principal Engineer, Payments", level: "Principal", location: "McLean, VA", remote: "Hybrid",
              employment_type: :full_time, compensation: "$210k base + bonus" },
      moves: {
        interviewing: email("Interview loop scheduling", from: greta, at: now - 30.days, body: <<~TEXT),
          Hi, the Payments team would like to bring you in for a four hour interview loop: architecture,
          coding, a leadership conversation and lunch with the team. Which days work over the next two
          weeks?

          Greta
        TEXT
        offer:
      }
    )
    take_part(opp, greta => :recruiter)
    asks(opp, offer, kind: :deadline, what: "Answer the written offer", due_on: today + 3)
    interview(opp, kind: :onsite, status: :done, at: now - 20.days, minutes: 240, contacts: [ greta ])
  end

  # Applied through an Agency that hasn't named the Company yet.
  def harborline_contract
    harbor = agency("Harborline Talent", "harborlinetalent.example")
    sam = contact("Sam Patel", "sam@harborlinetalent.example", employer: harbor)

    opp = opportunity(
      email("Contract role with a fintech client", from: sam, at: now - 8.days, body: <<~TEXT),
        Hello Rob,

        I'm working with a mid-size fintech in Boston that needs a Senior Ruby Developer, contract to
        hire, fully remote, at $95/hr. Your Rails and Postgres work on invoice processing is a close
        match. I can't share the client's name until you're happy for me to submit you. Interested?

        Sam Patel, Harborline Talent
      TEXT
      stage: :prospect, agency: harbor,
      role: { title: "Senior Ruby Developer", employment_type: :contract_to_hire, compensation: "$95/hr",
              remote: "Remote", other_details: "Client is a mid-size fintech in Boston, name not yet given." },
      moves: { applied: email("Re: Contract role with a fintech client", from: sam, at: now - 6.days, body: <<~TEXT) }
        Thanks for the go-ahead. I've submitted your profile to the client today and will let you
        know as soon as I hear back.

        Sam
      TEXT
    )
    take_part(opp, sam => :recruiter)
  end

  # Applied directly, with a recruiter named.
  def twilio_billing
    twilio = company("Twilio", "twilio.com")
    rafael = contact("Rafael Duarte", "rduarte@twilio.com", employer: twilio)

    opp = opportunity(
      email("Thanks for applying to Twilio", from: "no-reply@hirepath.example", at: now - 10.days, body: <<~TEXT),
        Thanks for your interest in Backend Engineer, Billing at Twilio. Rafael Duarte from our
        recruiting team is reviewing your application.
      TEXT
      stage: :applied, company: twilio,
      role: { title: "Backend Engineer, Billing", location: "Denver, CO", employment_type: :full_time }
    )
    take_part(opp, rafael => :recruiter)
  end

  # Applied directly, nothing heard yet.
  def datadog_platform
    opportunity(
      email("Application confirmation: Platform Engineer", from: "notifications@talentdesk.example", at: now - 2.days,
                                                           body: <<~TEXT),
        Datadog has received your application for Platform Engineer (Remote). We review every
        application and will be in touch about next steps.
      TEXT
      stage: :applied, company: company("Datadog", "datadoghq.com"),
      role: { title: "Platform Engineer", remote: "Remote", employment_type: :full_time }
    )
  end

  # Prospect: outreach not yet acted on.
  def duolingo_outreach
    duolingo = company("Duolingo", "duolingo.com")
    june = contact("June Park", "junepark@duolingo.com", employer: duolingo)

    opp = opportunity(
      email("Duolingo is hiring, would love to chat", from: june, at: now - 1.day, body: <<~TEXT),
        Hi Rob! Fellow RIT computer science grad here. We're growing the mobile platform team at
        Duolingo and I think your experience would be a great fit for our Lead Engineer opening. It's remote within the US or Canada. Would you
        be up for a quick chat?

        June
      TEXT
      stage: :prospect, company: duolingo,
      role: { title: "Lead Engineer, Mobile Platform", remote: "Remote (US/Canada)" }
    )
    take_part(opp, june => :recruiter)
  end

  # Prospect through an Agency, which named the client in a second Email: a Company known only by
  # name, with no domain. The owner owes Theo an answer, overdue.
  def keystone_director_search
    pitch = email("Director of Engineering search", from: theo, at: now - 3.days, body: <<~TEXT)
      I'm running a Director of Engineering search for a consumer health client, about 80 engineers
      across three product groups. Your name came up twice, both times from people who worked with
      you on patient-facing products at CoverMyMeds. Open to a confidential conversation?

      Theo Grant, Keystone Search
    TEXT
    opp = opportunity(
      pitch, stage: :prospect, agency: keystone,
             role: { title: "Director of Engineering", level: "Director", other_details: "Consumer health app, about 80 engineers." }
    )
    opp.emails << email("Re: Director of Engineering search", from: theo, at: now - 1.day, body: <<~TEXT)
      Following up: the client has agreed I can share their name. It's Calm, the meditation and sleep
      app. Happy to tell you more about the team on a call.

      Theo
    TEXT
    opp.update!(company: company("Calm"))
    take_part(opp, theo => :recruiter)
    asks(opp, pitch, kind: :reply_owed, what: "Tell Theo whether to go ahead with the Director search", due_on: today - 1)
  end

  # Went quiet after the screen; apply_rules makes it Ghosted.
  def gitlab_gone_quiet
    gitlab = company("GitLab", "gitlab.com")
    hana = contact("Hana Ito", "hana.ito@gitlab.com", employer: gitlab)

    opp = opportunity(
      email("GitLab: let's talk", from: hana, at: now - 50.days, body: <<~TEXT),
        Hi Rob! I came across your profile, Rails and React at TriumphPay and Django back at Babl
        Media, and think you'd be a strong fit for our Senior Full-stack Engineer opening. GitLab is all-remote. Would you like to apply?

        Hana
      TEXT
      stage: :applied, company: gitlab, role: { title: "Senior Full-stack Engineer", remote: "Remote" },
      moves: { screening: email("Screen scheduled", from: hana, at: now - 44.days, body: <<~TEXT) }
        Your 30 minute screen is booked. Speak soon!

        Hana
      TEXT
    )
    take_part(opp, hana => :recruiter)
    interview(opp, kind: :phone_screen, status: :done, at: now - 40.days, minutes: 30, contacts: [ hana ])
  end

  # The owner applied, then a recruiter wrote about the same opening. The tracker merged the two
  # on its own, and Flagged it; the recruiter's Role title waits as a Suggested change.
  def shopify_automatic_merge
    shopify = company("Shopify", "shopify.com")
    noor = contact("Noor Haddad", "noor.haddad@shopify.com", employer: shopify)

    applied = opportunity(
      email("Thanks for applying to Shopify", from: "no-reply@applyflow.example", at: now - 15.days, body: <<~TEXT),
        Thanks for applying for Senior Backend Developer. We're reviewing applications and will be in
        touch about next steps.
      TEXT
      stage: :applied, company: shopify,
      role: { title: "Senior Backend Developer", remote: "Remote (Americas)", employment_type: :full_time }
    )
    outreach = email("Sr. Backend Developer at Shopify", from: noor, at: now - 5.days, body: <<~TEXT)
      Hi Rob! I recruit for Shopify's Checkout team. We have a Sr. Backend Developer opening, remote
      in the Americas, with a base of $170k-$190k CAD equivalent. A decade of Rails, from Babl Media
      to TriumphPay, is exactly what the team needs. Would you like to chat?

      Noor
    TEXT
    from_recruiter = opportunity(outreach, stage: :prospect, company: shopify,
                                           role: { title: "Sr. Backend Developer", compensation: "$170k-$190k base" })
    take_part(from_recruiter, noor => :recruiter)
    AutomaticMerge.merge_if_sure!(applied, from_recruiter, revealed: false, email: outreach) or
      raise "the Shopify pair should merge automatically"
  end

  # An application and a recruiter's outreach with similar Role titles, which may be two real
  # openings, so the tracker only suggests merging them.
  def stripe_merge_suggestion
    stripe = company("Stripe", "stripe.com")
    lena = contact("Lena Vogel", "lvogel@stripe.com", employer: stripe)

    applied = opportunity(
      email("Your Stripe application", from: "no-reply@hirepath.example", at: now - 18.days, body: <<~TEXT),
        Thanks for applying for Software Engineer, Payments at Stripe. We'll be in touch if your
        background is a match for the team.
      TEXT
      stage: :applied, company: stripe,
      role: { title: "Software Engineer, Payments", location: "Seattle, WA", employment_type: :full_time }
    )
    outreach = email("Senior Software Engineer, Payments", from: lena, at: now - 2.days, body: <<~TEXT)
      Hi, I lead recruiting for Payments infrastructure at Stripe. We're hiring a Senior Software
      Engineer in Seattle or remote, and your work on freight invoice payments at TriumphPay stood
      out. Open to a call?

      Lena
    TEXT
    from_recruiter = opportunity(outreach, stage: :prospect, company: stripe,
                                           role: { title: "Senior Software Engineer, Payments" })
    take_part(from_recruiter, lena => :recruiter)
    MergeSuggestion.suggest!(applied, from_recruiter, reason: :similar_role, email: outreach)
  end

  # Rejected by Email, Flagged.
  def riot_rejection
    opportunity(
      email("Riot Games application", from: "no-reply@applyflow.example", at: now - 40.days, body: <<~TEXT),
        Thanks for applying for Senior Gameplay Engineer at Riot Games. We'll review your application
        and reach out if there's a fit.
      TEXT
      stage: :applied, company: company("Riot Games", "riotgames.com"), role: { title: "Senior Gameplay Engineer" },
      moves: { rejected: email("Update on your Riot Games application", from: "no-reply@applyflow.example",
                                                                         at: now - 25.days, body: <<~TEXT) }
        Thank you for your interest in Senior Gameplay Engineer. After careful review we've decided to
        move forward with other candidates whose experience more closely matches the role.
      TEXT
    )
  end

  # Withdrawn: the owner turned it down, then moved it by hand.
  def keystone_fractional_cto
    opp = opportunity(
      email("Fractional CTO opportunity", from: theo, at: now - 35.days, body: <<~TEXT),
        A seed-stage client is after a fractional CTO, two days a week for six months. Any interest?

        Theo
      TEXT
      stage: :prospect, agency: keystone, role: { title: "Fractional CTO", employment_type: :contract }
    )
    opp.emails << email("Re: Fractional CTO opportunity", from: OWNER, to: theo, at: now - 33.days, direction: :sent,
                                                           body: <<~TEXT)
      Thanks Theo, I appreciate you thinking of me. I've loved the early-stage side since founding
      Babl Media, but I'm only looking at full-time roles right now. Happy to stay in touch.

      Rob
    TEXT
    StageChanges.by_hand!(opp, :withdrawn, at: now - 33.days)
    take_part(opp, theo => :recruiter)
  end

  # Stopped by the cheap rules before the LLM, so only their headers are kept.
  def filtered_emails
    filtered("Your weekly deals are here", from: "deals@shopsmart.example", at: now - 2.days, rule: "noise_list")
    filtered("Last chance: 40% off", from: "deals@shopsmart.example", at: now - 9.days, rule: "noise_list")
    filtered("This week in Ruby", from: "digest@devweekly.example", at: now - 4.days, rule: "no_match")
    filtered("This week in Ruby", from: "digest@devweekly.example", at: now - 11.days, rule: "no_match")
    filtered("Your class booking is confirmed", from: "noreply@cityfitness.example", at: now - 6.days, rule: "no_match")
  end

  # Checked, relevant to nothing.
  def lookalike
    email("30 new jobs for Backend Engineer", from: "jobalerts-noreply@jobs.example", at: now - 1.day,
          relevant: false, relevance_reason: "Job alert, not written to the owner", body: <<~TEXT)
      Backend Engineer jobs near you: 30 new matches this week. See all jobs.
    TEXT
  end

  # What the app's own rules make from all that: GitLab's Quiet period ran out, so it is Ghosted
  # with a Flag, and the Interviews get their Prep and Thank-you Follow-ups.
  def apply_rules
    StageChanges.sweep_quiet_periods!(now:)
    FollowUpSweep.call(now:)
  end

  def keystone
    @keystone ||= agency("Keystone Search", "keystonesearch.example")
  end

  def theo
    @theo ||= contact("Theo Grant", "theo@keystonesearch.example", employer: keystone)
  end

  def company(name, *domains)
    organization(Company.new(name:), domains)
  end

  def agency(name, *domains)
    organization(Agency.new(name:), domains)
  end

  def organization(record, domains)
    domains.each { record.add_domain(_1) }
    record.tap(&:save!)
  end

  def contact(name, *addresses, employer: nil)
    Contact.new(name:, employer:).tap { |contact| addresses.each { contact.add_address(_1) } }.tap(&:save!)
  end

  def today
    now.to_date
  end

  # Starts an Opportunity from its first Email, then moves it to each later Stage in turn by the
  # Email that names it, Flagged as reading that Email would be. role: its Role fields.
  def opportunity(first_email, stage:, role: {}, moves: {}, **attributes)
    role = role.transform_keys { :"role_#{_1}" }
    Opportunity.start!(stage:, cause: :email, email: first_email, at: first_email.sent_at, **role, **attributes).tap do |opp|
      opp.emails << first_email
      moves.each { |to, mail| move(opp, to, mail) }
    end
  end

  def move(opportunity, to, email)
    opportunity.emails << email
    read = StageChanges.read_from_email(opportunity, to, email:)
    read.moved? or raise "#{email.subject} should move the Opportunity to #{to}"
    StageChanges.flag_read!(read.change)
  end

  # A Follow-up the Email asks for, added as extraction adds them.
  def asks(opportunity, email, kind:, what:, due_on:)
    ask = { "kind" => kind.to_s, "what" => what, "due_on" => due_on.iso8601 }
    ExtractionApplier::FollowUps.new(opportunity, email:).apply!(asks: [ ask ], completed: [])
  end

  # parts: each Contact and the part, or parts, they play.
  def take_part(opportunity, parts)
    parts.each do |contact, contact_parts|
      Array(contact_parts).each { Participant.create!(opportunity:, contact:, part: _1) }
    end
  end

  def interview(opportunity, kind:, status:, at: nil, minutes: nil, contacts: [], **rest)
    Interview.create!(opportunity:, kind:, status:, starts_at: at, duration_minutes: minutes,
                      time_zone: at && @zone_name, contacts:, **rest)
  end

  def inbox
    # Connected for two months, with its Backfill long read and its Filtered senders skimmed. Every
    # demo Email came after the Backfill, so the app treats the moves they caused as news.
    @inbox ||= Inbox.create!(provider: :fastmail, address: OWNER, status: :connected, backfill_from: now - 3.months,
                             backfilled_at: now - 2.months, filtered_senders_prompted_at: now)
  end

  # An Email in the made-up Inbox with its text stored. from and to are addresses or Contacts.
  # Incoming ones are checked and relevant unless told otherwise; the owner's sent ones wait
  # unprocessed, as sent mail does.
  def email(subject, from:, at:, body:, to: OWNER, direction: :incoming, relevant: true, relevance_reason: nil)
    from = address_of(from)
    to = [ address_of(to) ]
    sent = direction == :sent
    store_email(subject, from:, to:, at:, direction:, processing_state: sent ? :unprocessed : :checked,
                         relevant: sent ? nil : relevant, relevance_reason:,
                         from_name: (OWNER_NAME if from == OWNER)) do |message_id|
      Mail.new(from: with_name(from), to: to.map { with_name(_1) }, subject:, date: at, message_id:, body:).to_s
    end
  end

  # A Filtered email: headers and the rule that stopped it, never a body.
  def filtered(subject, from:, at:, rule:)
    store_email(subject, from:, to: [ OWNER ], at:, direction: :incoming, processing_state: :filtered, prefilter_rule: rule)
  end

  # Each Email starts its own thread in the made-up Inbox. The block gives its raw source.
  def store_email(subject, from:, to:, at:, **attributes)
    @count = (@count || 0) + 1
    message_id = "<demo-#{@count}@#{from.split('@').last}>"
    Email.create!(inbox:, mailbox: "INBOX", uidvalidity: 1, uid: @count, thread_key: message_id, message_id:,
                  subject:, from_address: from, to_addresses: to, sent_at: at,
                  raw_source: block_given? ? yield(message_id) : nil, **attributes)
  end

  # The owner's address as a mail header shows it, with his name.
  def with_name(address)
    address == OWNER ? "#{OWNER_NAME} <#{OWNER}>" : address
  end

  def address_of(party)
    party.is_a?(Contact) ? party.addresses.first.address : party
  end
end
