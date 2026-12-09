# Find on LinkedIn and Search again on the Interview row or in the People list
# (docs/contact-profiles-spec.md section 4): searches LinkedIn for a Contact's Possible matches, for
# someone ContactProfile.eligible? with a name. With no Company LinkedIn page the search is by name
# only. Email-only Contacts get only Paste their LinkedIn URL. While the Apify key is failing the
# search waits for it (section 9).
class Contacts::LinkedinSearchesController < ApplicationController
  not_available_in_demo :look_up_on_linkedin

  def create
    contact = Contact.find(params[:contact_id])
    search = LinkedinSearch.start!(contact) if ContactProfile.eligible?(contact)
    return head :not_found unless search

    redirect_back_or_to root_path, notice: linkedin_notice(search, waiting: "look for #{contact.display_name}",
                                                           notice: "Looking for #{contact.display_name} on LinkedIn. It takes a minute or so.")
  end
end
