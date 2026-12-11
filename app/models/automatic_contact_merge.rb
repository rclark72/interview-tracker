# Merges two Contacts on its own, with a Flag, when it is sure they are one person
# (docs/adr/0004-every-merge-automatic-and-undoable.md; contact profiles spec, section 8). It is
# sure when:
# - they have the same full name, two words or more (case and spacing aside), at the same Company
#   or Agency: a Contact known by name only who later turns up with an address, or someone writing
#   from two addresses.
# - the owner confirms or pastes a LinkedIn URL that is already the other's Contact profile
#   (ContactProfile.paste!): they have the same confirmed Contact profile, which stays settled.
# Never when both have a confirmed Contact profile and the two differ: the owner has already said
# they are two people, so LikelyDuplicates suggests a namesake instead, and a paste offers the merge
# (ContactProfile::TakenByAnotherContact). Never for a pair called not the same (Merge.not_same?:
# the owner said so, or a Merge of the two was undone).
#
# The one known first carries on. The merge is a HandMerge, recorded as a Merge like every other,
# with the Email that brought the two together when extraction did, and leaves a Flag; undoing
# either splits the two apart again, Participants and places on Interviews included
# (Merge#undo!). A Merge of two Companies or two Agencies that brings two such Contacts to one
# employer merges them too (Merge::Journal#queue_after_merge); undoing that Merge leaves the
# Contact merge, which has its own Flag.
class AutomaticContactMerge
  # Merges every Contact surely the same person as contact by name into the one known first.
  # email: the Email whose extraction made or changed contact, if any. Returns the Contact that
  # carries on.
  def self.merge_same_name!(contact, email: nil)
    contact.reload
    namesakes(contact).each do |other|
      other.reload
      next unless same_name?(contact, other)

      kept, gone = [ contact, other ].sort_by(&:id)
      merge!(kept, gone, reason: :same_full_name, email:)
      contact = kept.reload
    end
    contact
  end

  # Whether contact is surely the same person as the Contact whose Contact profile the owner has
  # just confirmed or pasted for them: never when contact has a confirmed Contact profile of their
  # own, which differs, as two Contacts never share one.
  def self.same_profile?(contact, profile)
    other = profile.contact
    !contact.merged_into_id && !other.merged_into_id && !contact.profile&.confirmed? && !Merge.not_same?(contact, other)
  end

  # Merges contact with the Contact whose Contact profile the owner has just confirmed or pasted
  # for them, that profile settled, once same_profile?. Returns the Merge.
  def self.merge_same_profile!(contact, profile)
    kept, gone = [ contact, profile.contact ].sort_by(&:id)
    merge!(kept, gone, reason: :same_profile, settled_profile: profile)
  end

  # The same full name at the same Company or Agency, both still around, without two different
  # confirmed Contact profiles, and never called not the same.
  def self.same_name?(first, second)
    return false if first.id == second.id || first.merged_into_id || second.merged_into_id
    return false unless first.same_employer?(second) && first.same_name?(second)
    return false if LikelyDuplicates.different_profiles?(first, second)

    !Merge.not_same?(first, second)
  end

  def self.namesakes(contact)
    return [] if contact.merged_into_id || !contact.full_name?

    Contact.same_employer_as(contact).where.not(name: [ nil, "" ]).order(:id).select { contact.same_name?(_1) }
  end

  def self.merge!(kept, other, reason:, settled_profile: nil, email: nil)
    Merge.transaction do
      HandMerge.new(kept, other, settled_profile:).merge_automatically!(email:, reason:).tap do |merge|
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge, email:)
      end
    end
  end
  private_class_method :namesakes, :merge!
end
