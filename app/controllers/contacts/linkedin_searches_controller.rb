# Find on LinkedIn and Search again on the Interview row or in the People list
# (docs/contact-profiles-spec.md section 4): searches LinkedIn for a Contact's Possible matches, for someone ContactProfile.eligible? with a
# name. With no Company LinkedIn page the search is by name only. Email-only Contacts get only
# Paste their LinkedIn URL.
class Contacts::LinkedinSearchesController < ApplicationController
  not_available_in_demo :look_up_on_linkedin

  def create
    contact = Contact.find(params[:contact_id])
    return head :not_found unless ContactProfile.eligible?(contact) && LinkedinSearch.start!(contact)

    redirect_back_or_to root_path, notice: "Looking for #{contact.display_name} on LinkedIn. It takes a minute or so."
  end
end
