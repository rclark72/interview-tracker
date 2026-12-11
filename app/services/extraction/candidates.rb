class Extraction
  # The Opportunities an Email may be about (release one spec, section 8). Thread links come
  # first: if any Email of this one's thread is linked, those Opportunities are the candidates.
  # Otherwise a shortlist of open Opportunities whose Company domain, Agency domain or Contact
  # address matches the sender or a recipient, or whose Company's name the subject or text names,
  # plus the matched Agencies' open Opportunities with a blank Company. The name catches mail from
  # a job board, an applicant tracking system or an Agency, whose domain is never the Company's.
  # It never searches the whole database, and may be empty.
  class Candidates
    # Ghosted counts as open here: a new related Email returns a Ghosted Opportunity to its Stage.
    SHORTLIST_STAGES = (Stage::OPEN + [ Stage::GHOSTED ]).freeze

    Result = Data.define(:opportunities, :source) do
      def ids = opportunities.map(&:id)
      def empty? = opportunities.empty?
    end

    def self.for(email)
      new(email).result
    end

    def initialize(email)
      @email = email
    end

    def result
      linked = thread_opportunities
      return Result.new(opportunities: linked, source: "thread") if linked.any?

      Result.new(opportunities: shortlist, source: "shortlist")
    end

    private

    # Linked by the Gmail thread id, the stored thread key, or a Message-ID either message names.
    def thread_opportunities
      emails = Email.where(inbox_id: @email.inbox_id, thread_key: @email.thread_key)
      emails = emails.or(Email.where(gm_thrid: @email.gm_thrid)) if @email.gm_thrid.present?
      emails = emails.or(Email.where(message_id: referenced_ids)) if referenced_ids.any?
      emails = emails.or(Email.where(in_reply_to: @email.message_id))
      ids = OpportunityEmail.where(email_id: emails.select(:id)).distinct.pluck(:opportunity_id)
      current(Opportunity.where(id: ids))
    end

    def referenced_ids
      @referenced_ids ||= [ *@email.references_header.to_s.split, @email.in_reply_to ].compact_blank.uniq
    end

    def shortlist
      companies = organizations(Company)
      agencies = organizations(Agency)
      contacts = Contact.joins(:addresses).where(contact_addresses: { address: addresses }).distinct.to_a
      # An Agency met through one of its people, not its domain: only its Company-less openings.
      contact_agencies = contacts.map(&:employer).select { |employer| employer.is_a?(Agency) }

      matched = Opportunity.where(company: companies + named_companies)
        .or(Opportunity.where(agency: agencies))
        .or(Opportunity.where(id: Participant.where(contact: contacts).select(:opportunity_id)))
        .or(Opportunity.where(agency: contact_agencies, company_id: nil))
      current(matched.where(stage: SHORTLIST_STAGES))
    end

    # Merged Opportunities stand for the one they were merged into.
    def current(scope)
      scope.includes(:merged_into).map(&:kept_opportunity).uniq.sort_by(&:id)
    end

    # Names whose key (OrganizationName) is shorter than this many characters, spaces included,
    # are too likely to turn up as ordinary words.
    SHORTEST_NAME = 3

    # Companies whose name the subject or the prepared text names as whole words, with case,
    # punctuation and legal suffix aside (OrganizationName).
    def named_companies
      text = [ @email.subject, @email.prepared_text ].compact.join("\n")
      return [] if text.blank?

      Company.unmerged.where("length(name_key) >= ?", SHORTEST_NAME).select { _1.named_in?(text) }
    end

    def organizations(klass)
      klass.joins(:domains).where(organization_domains: { domain: domains }).distinct.to_a
    end

    # Everyone on the Email except the owner's own Inboxes.
    def addresses
      @addresses ||= begin
        all = [ @email.from_address, *@email.to_addresses, *@email.cc_addresses ].map { ContactAddress.normalize(_1) }
        (all - Inbox.pluck(:address)).compact_blank.uniq
      end
    end

    def domains
      addresses.map { |address| address.split("@", 2).last }.uniq.reject { ExcludedDomains.excluded?(_1) }
    end
  end
end
