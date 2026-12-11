# Which Companies, Agencies and Contacts may be the same as one just made or changed, each pair
# becoming a Merge suggestion for the owner (docs/adr/0004-every-merge-automatic-and-undoable.md):
#
# - two Companies, or two Agencies, whose names are close but not the same once case,
#   punctuation and legal suffixes are ignored (OrganizationName): every word of one is in the
#   other ("Acme" and "Acme Robotics"). A Company and an Agency are never paired: one recorded as
#   the other is a hand correction, not a Merge.
# - two Contacts at one Company or Agency with the same first name, one of them known by first
#   name only ("Sarah" and "Sarah Chen").
# - two Contacts at one Company or Agency with the same full name whose confirmed Contact profiles
#   differ: the owner has already said they are two people, so they are never merged
#   automatically, but they may still be one.
#
# Each kind calls its own rule when a record is made or changed (OrganizationName for Companies and
# Agencies, Contact and ContactProfile for Contacts), and a Merge of two Companies or two Agencies
# calls the Contact rules for the Contacts it moved, who may now be at one Company or Agency with
# someone already known there (Merge::Journal#queue_after_merge). Records merged away are left
# out, and a pair called not the same, or whose Merge was undone, is never suggested again
# (MergeSuggestion.suggest!). Two Contacts it is sure of, the same full name at one Company or
# Agency, are merged automatically instead (AutomaticContactMerge). The Automatic merges of
# Companies come with slice M5 (https://github.com/rclark72/interview-tracker/issues/202).
module LikelyDuplicates
  module_function

  def suggest_close_names(organization)
    return if organization.merged_into_id

    words = OrganizationName.words(organization.name_key).uniq
    return if words.empty?

    others = organization.class.unmerged.where.not(id: organization.id).where.not(name_key: organization.name_key)
    others.select(:id, :name_key).find_each do |other|
      other_words = OrganizationName.words(other.name_key)
      next unless (words - other_words).empty? || (other_words - words).empty?

      MergeSuggestion.suggest!(organization, other, reason: :close_names)
    end
  end

  # Two Contacts it is sure of are merged instead, before anything is suggested
  # (AutomaticContactMerge).
  def suggest_contacts(contact)
    return if contact.merged_into_id

    contact = AutomaticContactMerge.merge_same_name!(contact)
    return if contact.merged_into_id || contact.employer_id.nil? || contact.name.blank?

    peers = Contact.unmerged.where(employer_type: contact.employer_type, employer_id: contact.employer_id)
                   .where.not(id: contact.id).where.not(name: [ nil, "" ]).includes(:profile)
    peers.find_each do |other|
      if same_first_name_only?(contact, other)
        MergeSuggestion.suggest!(contact, other, reason: :same_first_name)
      elsif different_profiles?(contact, other)
        MergeSuggestion.suggest!(contact, other, reason: :different_profiles)
      end
    end
  end

  # Once the Merge that brought Contacts to one Company or Agency is undone, their open suggestions with
  # someone no longer at the same Company or Agency go: they were suggested only for being there.
  def drop_apart(contacts)
    contacts.each do |contact|
      MergeSuggestion.open.involving(contact).includes(:record, :other_record).find_each do |suggestion|
        suggestion.destroy! unless suggestion.records.map { [ _1.employer_type, _1.employer_id ] }.uniq.one?
      end
    end
  end

  # The same first word of their names, and at most one of them has a last name too.
  def same_first_name_only?(contact, other)
    return false if contact.full_name? && other.full_name?

    first_word(contact) == first_word(other)
  end

  # The same full name, two words or more, and each has their own confirmed Contact profile.
  def different_profiles?(contact, other)
    contact.full_name? && contact.name.squish.casecmp?(other.name.squish) &&
      [ contact, other ].all? { _1.profile&.confirmed? } && contact.profile.linkedin_url != other.profile.linkedin_url
  end

  def first_word(contact) = contact.name.squish.split.first.downcase
end
