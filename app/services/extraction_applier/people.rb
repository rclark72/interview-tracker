class ExtractionApplier
  # Finds or makes the Contacts an Email names on one Opportunity, and their Participants
  # (release one spec, section 9).
  #
  # - A person with an address is the Contact with that address. Failing that, a Contact known
  #   only by name is given the address, when the name-only rule below finds one. Else a new one.
  # - A person known only by name is reused only if already on that Opportunity, or working at its
  #   Company (or its Agency, for an Opportunity met through one). Otherwise a new Contact is made.
  # - The owner is never a Contact.
  # - A Contact whose parts the owner set by hand on that Opportunity is given no other part there.
  # - Who a Contact works for is a hint: the Company or Agency of their address's domain, else the
  #   one the Email says they work for, when it is known. It follows the latest Email.
  class People
    def initialize(opportunity, owner_addresses:)
      @opportunity = opportunity
      @owner_addresses = owner_addresses
    end

    # A person the Email names with their part. Returns the Contact, or nil for the owner or a
    # person with neither name nor address.
    def participant!(name:, address:, part:, works_for: nil)
      contact = contact_for(name:, address:)
      return unless contact

      hint_employer(contact, address:, works_for:)
      contact.save!
      unless Participant.locked?(contact:, opportunity: @opportunity)
        Participant.find_or_create_by!(contact:, opportunity: @opportunity, part:)
      end
      contact
    end

    # A person in an Interview, from the invite's attendees or the Email's text. Made an
    # interviewer on the Opportunity unless they already take part in it.
    def interviewer!(name:, address: nil)
      contact = contact_for(name:, address:)
      return unless contact

      hint_employer(contact, address:) if contact.employer.nil?
      contact.save!
      unless Participant.exists?(contact:, opportunity: @opportunity)
        Participant.create!(contact:, opportunity: @opportunity, part: :interviewer)
      end
      contact
    end

    private

    def contact_for(name:, address:)
      name = name.to_s.squish.presence
      address = usable_address(address)
      return if owner_address?(address)

      if address
        by_address(address, name)
      elsif name
        known_by_name(name) || Contact.new(name:)
      end
    end

    def by_address(address, name)
      contact = Contact.for_address(address)
      if contact
        contact.name = name if contact.name.blank? && name
        return contact
      end

      contact = (known_by_name(name, without_address: true) if name) || Contact.new(name:)
      contact.add_address(address)
      contact
    end

    # The name-only rule: the same name, on this Opportunity or working at its Company or Agency.
    def known_by_name(name, without_address: false)
      scope = Contact.unmerged.where("lower(contacts.name) = ?", name.downcase).order(:id)
      scope = scope.where.missing(:addresses) if without_address
      employers = [ @opportunity.company, @opportunity.agency ].compact

      scope.where(id: Participant.where(opportunity: @opportunity).select(:contact_id)).first ||
        (scope.where(employer: employers).first if employers.any?)
    end

    def hint_employer(contact, address:, works_for: nil)
      employer = by_domain(address) || by_name(works_for)
      contact.employer = employer if employer
    end

    def by_domain(address)
      address = usable_address(address)
      return unless address

      domain = address.split("@", 2).last
      Company.for_domain(domain) || Agency.for_domain(domain)
    end

    def by_name(works_for)
      name = works_for.to_s.squish.downcase.presence
      return unless name

      known = [ @opportunity.company, @opportunity.agency ].compact.find { _1.name.downcase == name }
      known || Company.unmerged.find_by("lower(name) = ?", name) || Agency.find_by("lower(name) = ?", name)
    end

    def usable_address(address)
      address = ContactAddress.normalize(address).presence
      address if address&.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
    end

    def owner_address?(address)
      @owner_addresses.include?(address)
    end
  end
end
