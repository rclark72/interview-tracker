# A Contact profile's photo copy (docs/contact-profiles-spec.md section 5), kept in its own blob
# column as there is no Active Storage. Pages link it with the lookup's time (v), so a Look up
# again gets a new address and each one can be cached for long.
class Contacts::Profiles::PhotosController < ApplicationController
  def show
    profile = Contact.find(params[:contact_id]).profile!
    return head :not_found if profile.photo.blank?

    expires_in 1.year, public: false
    send_data profile.photo, type: profile.photo_content_type, disposition: :inline
  end
end
