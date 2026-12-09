class OpportunitiesController < ApplicationController
  def show
    @opportunity = Opportunity.find(params[:id])
    # A merged-away Opportunity lives on in the one it went into.
    return redirect_to @opportunity.kept_opportunity if @opportunity.merged_into_id

    prototype_contact_profiles
  end

  private

  # PROTOTYPE, throwaway: ?variant= shows the Contact profile variants (Prototype::ContactProfiles).
  # Variant C's Contact page and Interview prep page ride on the same route: ?contact= and ?prep=.
  def prototype_contact_profiles
    return unless Rails.env.development? && params[:variant]

    @proto = Prototype::ContactProfiles.new(@opportunity, params)
    if @proto.variant == "C" && params[:contact]
      render "prototype/contact_profiles/contact_page"
    elsif @proto.variant == "C" && params[:prep]
      render "prototype/contact_profiles/prep_page"
    end
  end
end
