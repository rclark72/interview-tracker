# None of these on a Contact's Possible matches (docs/contact-profiles-spec.md section 4): every
# one shown is remembered as not them, and the Contact is not found, with Search again and Paste
# their LinkedIn URL. This is them goes through Contacts::ProfilesController#create, as a paste.
class Contacts::PossibleMatchesController < ApplicationController
  def destroy
    contact = Contact.find(params[:contact_id])
    contact.linkedin_search&.none_of_these!
    redirect_back_or_to root_path, notice: "None of them is #{contact.display_name}."
  end
end
