# A hand merge of two Contacts, from the People list on an Opportunity page, or from "This is
# already {other Contact}. Merge them?" under a person, which opens it with that Contact profile
# settled (profile_id; docs/contact-profiles-spec.md section 8).
class Contacts::MergesController < MergesController
  private

  def merge_scope
    Contact.includes(:addresses, :employer)
  end

  # The Contact profile settled, only if it is one of the two Contacts'.
  def settled
    profile = ContactProfile.find_by(id: params[:profile_id], contact_id: [ @record.id, @other.id ]) if params[:profile_id].present?
    profile ? { settled_profile: profile } : {}
  end
end
