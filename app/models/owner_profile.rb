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
    profile.look_up_later
    true
  end

  # Clearing the URL deletes the Owner profile, photo and raw record included (spec's call), and
  # the briefs on proposed and scheduled Interviews are written again without the common ground it
  # gave (section 7). Returns whether there was one.
  def self.clear!
    return false unless (profile = current)

    profile.destroy!
    rewrite_briefs
    true
  end

  # The briefs on proposed and scheduled Interviews, written again in the background. Done and
  # cancelled ones keep theirs as they were (section 7).
  def self.rewrite_briefs = InterviewerBrief.on_open_interviews.find_each(&:write_later)

  # LinkedinProfile's hook, once a lookup has found it: the briefs are written again to find the
  # common ground (section 7).
  def arrived = self.class.rewrite_briefs

  private

  # LinkedinProfile's hook: the job that looks it up.
  def lookup_job = LookUpOwnerProfileJob
end
