# The Contact profile, under each person on an Interview row and each hiring manager in the People
# list (docs/contact-profiles-spec.md sections 4, 5 and 10): Paste their LinkedIn URL, or This is
# them on a Possible match, which posts its URL as a paste would; Look up again; and Not them. A
# paste is only for someone LinkedinLookup.eligible?, and Look up again for anyone but an Agency
# recruiter while an Apify key is saved (LinkedinLookup.look_up_again?); Not them works on any
# profile kept. A refused paste is said beside that person's paste box;
# one that is already another Contact's Contact profile asks whether to merge the two (section 8).
# While the Apify key is failing a paste and Look up again still count, and wait for the key
# (section 9).
class Contacts::ProfilesController < ApplicationController
  not_available_in_demo :look_up_on_linkedin, only: %i[create update]

  before_action { @contact = Contact.find(params[:contact_id]) }

  def create
    return head :not_found unless LinkedinLookup.eligible?(@contact)

    profile = ContactProfile.paste!(@contact, params[:linkedin_url])
    redirect_back_or_to root_path, notice: linkedin_notice(profile, waiting: "look up #{@contact.display_name}",
                                                           notice: "Looking up #{@contact.display_name} on LinkedIn. It takes a minute or so.")
  rescue ContactProfile::Refused => refusal
    flash[:linkedin_paste] = { "contact_id" => @contact.id, "message" => refusal.message, "pasted" => params[:linkedin_url].to_s.truncate(200) }
    # Already another Contact's: the merge is offered, with that Contact profile settled (section 8).
    flash[:linkedin_paste]["merge"] = refusal.merge_params if refusal.is_a?(ContactProfile::TakenByAnotherContact)
    redirect_back_or_to root_path
  end

  # Look up again: replaces everything once the new answer lands; until then what it showed stays.
  def update
    return head :not_found unless LinkedinLookup.look_up_again?(@contact)

    profile = @contact.profile!.tap(&:look_up_again!)
    redirect_back_or_to root_path, notice: linkedin_notice(profile, waiting: "look up #{@contact.display_name}",
                                                           notice: "Looking up #{@contact.display_name} on LinkedIn again.")
  end

  # Not them: deletes the profile, its photo and raw record, and remembers its URL.
  def destroy
    @contact.profile!.not_them!
    redirect_back_or_to root_path, notice: "Removed that LinkedIn profile from #{@contact.display_name}."
  end
end
