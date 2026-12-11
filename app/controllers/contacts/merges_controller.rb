# A hand merge of two Contacts, from the People list on an Opportunity page, or from "This is
# already {other Contact}. Merge them?" under a person, which opens it with that Contact profile
# settled (profile_id; docs/contact-profiles-spec.md section 8). The confirm screen's question
# "Which LinkedIn profile is theirs?" settles it the same way.
class Contacts::MergesController < MergesController
  private

  def merge_scope
    Contact.unmerged.includes(:addresses, :employer)
  end

  # The Contact profile settled, only if it is one of the two Contacts'.
  def settled_profile
    ContactProfile.find_by(id: params[:profile_id], contact_id: [ @record.id, @other.id ]) if params[:profile_id].present?
  end
end
