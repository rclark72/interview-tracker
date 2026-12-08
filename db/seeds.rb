# Made-up job search for building and trying the tracker UI. Every name, domain and address is
# invented (.example domains). Runs once: it does nothing when any Opportunity exists, so
# `bin/rails db:seed:replant` starts over.
#
# Stages move through the same rules the app uses, so each Opportunity carries a believable
# history of Stage changes, mostly caused by Emails. Times are relative to now, so the coming
# week always has Interviews in it.

if Opportunity.exists?
  puts "Seeds skipped: Opportunities already exist."
  return
end

module Seeds
  module_function

  def now
    @now ||= Time.current.change(min: 0)
  end

  def company(name, *domains, notes: nil)
    Company.new(name:, notes:).tap { |company| domains.each { company.add_domain(_1) } }.tap(&:save!)
  end

  def agency(name, *domains)
    Agency.new(name:).tap { |agency| domains.each { agency.add_domain(_1) } }.tap(&:save!)
  end

  def contact(name, *addresses, employer: nil)
    Contact.new(name:, employer:).tap { |contact| addresses.each { contact.add_address(_1) } }.tap(&:save!)
  end

  def inbox
    Inbox.find_or_create_by!(provider: :fastmail, address: "owner@home.example")
  end

  # Where a seeded Email sits in the made-up Inbox. Each one starts its own thread.
  def location(message_id)
    @uid = (@uid || 0) + 1
    { inbox:, mailbox: "INBOX", uidvalidity: 1, uid: @uid, thread_key: message_id }
  end

  def email(subject, from:, at:, direction: :incoming, to: [ "owner@home.example" ])
    @count = (@count || 0) + 1
    message_id = "<seed-#{@count}@#{from.split('@').last}>"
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

  def interview(opportunity, kind:, status:, at: nil, minutes: nil, zone: "America/New_York", contacts: [], **rest)
    Interview.create!(opportunity:, kind:, status:, starts_at: at, duration_minutes: minutes,
                      time_zone: at && zone, contacts:, **rest)
  end
end

ActiveRecord::Base.transaction do
  s = Seeds
  now = s.now

  # Companies and Agencies
  northwind = s.company("Northwind Freight", "northwindfreight.example", "nwf.example",
                        notes: "Logistics platform, Series C. Friend from the old team works there.")
  lumen = s.company("Lumen Health", "lumenhealth.example")
  quarry = s.company("Quarry Labs", "quarrylabs.example")
  tidewater = s.company("Tidewater Bank", "tidewaterbank.example", "tidewater-careers.example")
  copperleaf = s.company("Copperleaf", "copperleaf.example")
  orbitly = s.company("Orbitly", "orbitly.example")
  fernhill = s.company("Fernhill Games", "fernhill.example")
  saltmarsh = s.company("Saltmarsh Analytics", "saltmarsh.example")
  bramble = s.company("Bramble", "bramble.example", notes: "Small team, fully remote.")
  harbor = s.agency("Harborline Talent", "harborlinetalent.example")
  keystone = s.agency("Keystone Search", "keystonesearch.example")

  # Contacts
  priya = s.contact("Priya Raman", "priya.raman@northwindfreight.example", employer: northwind)
  marcus = s.contact("Marcus Bell", "mbell@nwf.example", employer: northwind)
  dana = s.contact("Dana Ortiz", "dana@lumenhealth.example", employer: lumen)
  wei = s.contact("Wei Chen", "wei.chen@lumenhealth.example", employer: lumen)
  ola = s.contact("Ola Nwosu", "ola@quarrylabs.example", "ola.nwosu@gmail.com", employer: quarry)
  greta = s.contact("Greta Lindqvist", "glindqvist@tidewaterbank.example", employer: tidewater)
  sam = s.contact("Sam Patel", "sam@harborlinetalent.example", employer: harbor)
  rafael = s.contact("Rafael Duarte", "rafael@copperleaf.example", employer: copperleaf)
  june = s.contact("June Park", "june@orbitly.example", employer: orbitly)
  theo = s.contact("Theo Grant", "theo@keystonesearch.example", employer: keystone)
  hana = s.contact("Hana Ito", "hana@bramble.example", employer: bramble)
  kofi = s.contact("Kofi Mensah", employer: lumen) # known by name only, from an interview invite

  # Interviewing: Northwind, technical round later this week, onsite proposed
  opp = s.opportunity(
    s.email("Senior Backend Engineer at Northwind", from: priya.addresses.first.address, at: now - 21.days),
    stage: :applied, company: northwind,
    role_title: "Senior Backend Engineer", role_level: "Senior", role_location: "Chicago, IL",
    role_remote: "Hybrid, 2 days in office", role_employment_type: :full_time,
    role_compensation: "$175k-$195k base", role_posting_url: "https://careers.northwindfreight.example/jobs/482",
    prep_notes: "Read up on their routing service. Ask about on-call load.",
    moves: [
      [ :screening, s.email("Quick chat this week?", from: priya.addresses.first.address, at: now - 17.days) ],
      [ :interviewing, s.email("Next steps: technical interview", from: priya.addresses.first.address, at: now - 9.days) ]
    ]
  )
  s.take_part(opp, priya, :recruiter)
  s.take_part(opp, marcus, :hiring_manager)
  s.take_part(opp, marcus, :interviewer)
  s.interview(opp, kind: :phone_screen, status: :done, at: now - 14.days, minutes: 30, contacts: [ priya ])
  s.interview(opp, kind: :technical, status: :scheduled, at: (now + 2.days).change(hour: 15), minutes: 60,
              zone: "America/Chicago", contacts: [ marcus ], calendar_uid: "seed-nwf-tech@northwindfreight.example")
  s.interview(opp, kind: :onsite, status: :proposed, contacts: [ marcus ],
              notes: "Priya mentioned a half-day onsite after the technical round.")

  # Interviewing: Lumen Health, a reschedule and a panel tomorrow
  opp = s.opportunity(
    s.email("Your application to Lumen Health", from: "no-reply@us.greenhouse-mail.io", at: now - 30.days),
    stage: :applied, company: lumen,
    role_title: "Staff Software Engineer, Platform", role_level: "Staff", role_location: "Remote (US)",
    role_remote: "Remote", role_employment_type: :full_time, role_compensation: "Not stated",
    moves: [
      [ :screening, s.email("Lumen Health: recruiter screen", from: dana.addresses.first.address, at: now - 20.days) ],
      [ :interviewing, s.email("Panel interview invitation", from: dana.addresses.first.address, at: now - 6.days) ]
    ]
  )
  s.take_part(opp, dana, :recruiter)
  s.take_part(opp, wei, :hiring_manager)
  s.take_part(opp, kofi, :interviewer)
  s.interview(opp, kind: :phone_screen, status: :done, at: now - 16.days, minutes: 30, contacts: [ dana ])
  s.interview(opp, kind: :technical, status: :scheduled, at: (now + 1.day).change(hour: 13), minutes: 90,
              contacts: [ wei, kofi ], notes: "Moved from Monday at their request.")

  # Screening: Quarry Labs, phone screen in four days
  opp = s.opportunity(
    s.email("Applied: Engineering Manager, Data", from: "owner@home.example", at: now - 12.days, direction: :sent,
            to: [ ola.addresses.first.address ]),
    stage: :applied, company: quarry,
    role_title: "Engineering Manager, Data", role_level: "Manager", role_location: "Austin, TX",
    role_remote: "On site", role_employment_type: :full_time,
    moves: [ [ :screening, s.email("Re: Engineering Manager, Data", from: ola.addresses.first.address, at: now - 4.days) ] ]
  )
  s.take_part(opp, ola, :hiring_manager)
  s.interview(opp, kind: :phone_screen, status: :scheduled, at: (now + 4.days).change(hour: 10), minutes: 45,
              zone: "America/Chicago", contacts: [ ola ])

  # Offer: Tidewater Bank
  opp = s.opportunity(
    s.email("Tidewater Bank application received", from: "careers@tidewater-careers.example", at: now - 45.days),
    stage: :applied, company: tidewater,
    role_title: "Principal Engineer, Payments", role_level: "Principal", role_location: "Charlotte, NC",
    role_remote: "Hybrid", role_employment_type: :full_time, role_compensation: "$210k base + bonus",
    offer_note: "Verbal: $215k base, 15% bonus, start in January. Written offer by Friday.",
    moves: [
      [ :interviewing, s.email("Interview loop scheduling", from: greta.addresses.first.address, at: now - 30.days) ],
      [ :offer, s.email("Great news from Tidewater", from: greta.addresses.first.address, at: now - 3.days) ]
    ]
  )
  s.take_part(opp, greta, :recruiter)
  s.interview(opp, kind: :onsite, status: :done, at: now - 20.days, minutes: 240, zone: "America/New_York",
              contacts: [ greta ])

  # Applied via an Agency, Company not yet disclosed
  opp = s.opportunity(
    s.email("Contract role with a fintech client", from: sam.addresses.first.address, at: now - 8.days),
    stage: :prospect, agency: harbor,
    role_title: "Senior Ruby Developer", role_employment_type: :contract_to_hire,
    role_compensation: "$95/hr", role_remote: "Remote",
    role_other_details: "Client is a mid-size fintech in Boston, name not yet given.",
    moves: [ [ :applied, s.email("Re: Contract role with a fintech client", from: sam.addresses.first.address, at: now - 6.days) ] ]
  )
  s.take_part(opp, sam, :recruiter)

  # Applied directly
  s.opportunity(
    s.email("Thanks for applying to Copperleaf", from: "jobs@copperleaf.example", at: now - 10.days),
    stage: :applied, company: copperleaf, role_title: "Backend Engineer, Billing", role_location: "Denver, CO",
    role_employment_type: :full_time
  ).tap { s.take_part(_1, rafael, :recruiter) }

  s.opportunity(
    s.email("Application confirmation: Platform Engineer", from: "no-reply@hire.lever.co", at: now - 2.days),
    stage: :applied, company: saltmarsh, role_title: "Platform Engineer", role_remote: "Remote",
    role_employment_type: :full_time
  )

  # Prospects: outreach not yet acted on
  opp = s.opportunity(
    s.email("Orbitly is hiring, would love to chat", from: june.addresses.first.address, at: now - 1.day),
    stage: :prospect, company: orbitly, role_title: "Lead Engineer, Mobile Platform", role_remote: "Remote (US/Canada)"
  )
  s.take_part(opp, june, :recruiter)

  opp = s.opportunity(
    s.email("Director of Engineering search", from: theo.addresses.first.address, at: now - 3.days),
    stage: :prospect, agency: keystone, role_title: "Director of Engineering", role_level: "Director",
    role_other_details: "Client is a Series B healthtech, about 80 engineers."
  )
  s.take_part(opp, theo, :recruiter)

  # Ghosted: Bramble went quiet after the screen
  opp = s.opportunity(
    s.email("Bramble: let's talk", from: hana.addresses.first.address, at: now - 50.days),
    stage: :applied, company: bramble, role_title: "Senior Full-stack Engineer", role_remote: "Remote",
    moves: [ [ :screening, s.email("Screen scheduled", from: hana.addresses.first.address, at: now - 44.days) ] ]
  )
  s.take_part(opp, hana, :recruiter)
  s.interview(opp, kind: :phone_screen, status: :done, at: now - 40.days, minutes: 30, contacts: [ hana ])
  StageChanges.ghost!(opp, at: now - 26.days)

  # Final Stages
  s.opportunity(
    s.email("Fernhill Games application", from: "no-reply@ashbyhq.com", at: now - 40.days),
    stage: :applied, company: fernhill, role_title: "Senior Gameplay Engineer",
    moves: [ [ :rejected, s.email("Update on your Fernhill application", from: "no-reply@ashbyhq.com", at: now - 25.days) ] ]
  )

  opp = s.opportunity(
    s.email("Fractional CTO opportunity", from: theo.addresses.first.address, at: now - 35.days),
    stage: :prospect, agency: keystone, role_title: "Fractional CTO", role_employment_type: :contract,
    moves: [ [ :withdrawn, s.email("Re: Fractional CTO opportunity", from: "owner@home.example", at: now - 33.days,
                                     direction: :sent, to: [ theo.addresses.first.address ]) ] ]
  )
  s.take_part(opp, theo, :recruiter)

  # Lookalikes: checked, relevant to nothing
  Email.create!(**s.location("<seed-alert-1@linkedin.example>"),
                message_id: "<seed-alert-1@linkedin.example>", from_address: "jobalerts-noreply@linkedin.example",
                subject: "30 new jobs for Backend Engineer", sent_at: now - 1.day, direction: :incoming,
                processing_state: :checked, relevant: false, relevance_reason: "Job alert, not written to the owner")
end

puts "Seeded #{Opportunity.count} Opportunities: " +
  Opportunity.group(:stage).count.map { |stage, count| "#{count} #{stage}" }.join(", ")
