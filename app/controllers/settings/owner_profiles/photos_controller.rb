module Settings
  module OwnerProfiles
    # The Owner profile's photo copy (docs/contact-profiles-spec.md section 3), served as a Contact
    # profile's is (Contacts::Profiles::PhotosController): linked with the lookup's time (v), so
    # each Look up again gets a new address and each one can be cached for long.
    class PhotosController < SettingsController
      def show
        profile = OwnerProfile.current
        return head :not_found if profile&.photo.blank?

        expires_in 1.year, public: false
        send_data profile.photo, type: profile.photo_content_type, disposition: :inline
      end
    end
  end
end
