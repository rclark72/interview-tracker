# The Contact profile, under each person on an Interview row and each hiring manager in the People
# list (docs/contact-profiles-spec.md sections 4, 5 and 10): Paste their LinkedIn URL, or This is
# them on a Possible match, which posts its URL as a paste would; Look up again; and Not them. A
# paste is only for someone LinkedinLookup.eligible?, and Look up again for anyone but an Agency
# recruiter while an Apify key is saved (LinkedinLookup.look_up_again?); Not them works on any
# profile kept. A refused paste is said beside that person's paste box. One that is already
# another Contact's Contact profile merges the two automatically, or, for two called not the same,
# asks whether to merge them (section 8).
# While the Apify key is failing a paste and Look up again still count, and wait for the key
# (section 9).
class Contacts::ProfilesController < ApplicationController
  not_available_in_demo :look_up_on_linkedin, only: %i[create update]

  before_action { @contact = Contact.find(params[:contact_id]) }

  def create
    return head :not_found unless LinkedinLookup.eligible?(@contact)

    profile = ContactProfile.paste!(@contact, params[:linkedin_url])
    return redirect_back_or_to(root_path, notice: merged_notice(profile.pasted_merge)) if profile.pasted_merge

    redirect_back_or_to root_path, notice: linkedin_notice(profile, waiting: "look up #{@contact.display_name}",
                                                           notice: "Looking up #{@contact.display_name} on LinkedIn. It takes a minute or so.")
  rescue ContactProfile::Refused => refusal
    flash[:linkedin_paste] = { "contact_id" => @contact.id, "message" => refusal.message, "pasted" => params[:linkedin_url].to_s.truncate(200) }
    # Already the Contact profile of someone called not the same: the merge is offered, with that Contact profile settled (section 8).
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

  private

  # The merged-away Contact gave their addresses to the one that carried on (Merge#other_addresses).
  def merged_notice(merge)
    "Merged #{merge.other.name.presence || merge.other_addresses.first} with #{merge.kept.display_name}: they have the same LinkedIn profile. " \
      "If they are two people, undo it from the Review list."
  end
end
