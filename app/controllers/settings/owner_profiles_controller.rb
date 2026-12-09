module Settings
  # "Your LinkedIn URL" next to the Apify key (docs/contact-profiles-spec.md section 3): saving a URL
  # looks up the Owner profile, saving it blank deletes it, and Look up again. Only while an Apify
  # key is saved, as every part of the feature, and never in the Demo, where nothing is looked up.
  # A refused URL is said beside the field; the same URL saved again looks up nothing and points
  # at Look up again. While the Apify key is failing a lookup waits for it (section 9).
  class OwnerProfilesController < SettingsController
    WAITING = "Waiting for your Apify key to look you up on LinkedIn.".freeze

    not_available_in_demo :look_up_on_linkedin

    before_action { head :not_found unless ApifyKey.saved? }

    def update
      typed = params[:linkedin_url].to_s
      notice = if typed.blank?
        "Removed your Owner profile." if OwnerProfile.clear!
      elsif OwnerProfile.save_url!(typed)
        OwnerProfile.current.waiting_for_key? ? WAITING : "Looking you up on LinkedIn. It takes a minute or so."
      else
        "That's already your LinkedIn URL. Look up again to refresh your Owner profile."
      end
      redirect_back_to_field notice:
    rescue LinkedinProfile::Refused => refusal
      redirect_back_to_field flash: { owner_profile_refused: { "message" => refusal.message, "typed" => typed.truncate(200) } }
    end

    # Look up again: replaces everything once the new answer lands; until then what it showed stays.
    def look_up_again
      profile = OwnerProfile.current or return head(:not_found)

      profile.look_up_again!
      redirect_back_to_field notice: profile.waiting_for_key? ? WAITING : "Looking you up on LinkedIn again."
    end

    private

    def redirect_back_to_field(**) = redirect_to(settings_path(anchor: "owner-profile"), status: :see_other, **)
  end
end
