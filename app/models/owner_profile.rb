# What LinkedIn says about the owner (Glossary: Owner profile; docs/contact-profiles-spec.md section
# 3), from "Your LinkedIn URL" in Settings. At most one: singleton is always true and unique, so a
# second row is refused, by the database too. Stored and looked up as a Contact profile is
# (LinkedinProfile), with the same URL rules. Clearing the URL deletes it (spec's call).
class OwnerProfile < ApplicationRecord
  include LinkedinProfile

  attr_readonly :singleton
  validates :singleton, inclusion: { in: [ true ] }, uniqueness: true

  # The one Owner profile, or nil while no URL is saved.
  def self.current = order(:id).first

  # Saves the URL typed in Settings as the owner's LinkedIn URL, and returns whether a lookup
  # started: a new URL starts one; one saved again unchanged doesn't (Look up again is for that).
  # Raises Refused for anything but a LinkedIn profile address.
  def self.save_url!(typed)
    url = normalize_url(typed) or raise Refused, NOT_A_PROFILE
    profile = current || new
    return false if profile.linkedin_url == url

    profile.assign_url(url)
    profile.save!
    LookUpOwnerProfileJob.perform_later(profile)
    true
  end

  # Clearing the URL deletes the Owner profile, photo and raw record included (spec's call).
  # Returns whether there was one.
  def self.clear! = current&.destroy!.present?

  # Look up again: what it shows stays until the new answer replaces it all. Interviewer briefs on
  # proposed or scheduled Interviews are written again from it once they exist (section 7, #171).
  def look_up_again!
    update!(status: :looking_up, failure_reason: nil)
    LookUpOwnerProfileJob.perform_later(self)
  end
end
