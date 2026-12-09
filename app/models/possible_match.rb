# A LinkedIn profile that might be a Contact's, found by searching their name, waiting for the owner
# to say whether it is them (Glossary: Possible match; docs/contact-profiles-spec.md section 4). Kept
# on the Contact, in LinkedIn's order, until their name or Company changes. Its photo is LinkedIn's
# own link, shown with initials under it for when the link has expired.
class PossibleMatch < ApplicationRecord
  # What one record of the search actor's "Short" answer says, before it is kept.
  Found = Data.define(:linkedin_url, :slug, :name, :headline, :location, :photo_url)

  belongs_to :contact

  validates :linkedin_url, presence: true, uniqueness: { scope: :contact_id }

  # A search record as a Found, or nil when it has no LinkedIn profile address.
  def self.from_record(record)
    url = ContactProfile.normalize_url(record["linkedinUrl"]) or return

    Found.new(linkedin_url: url, slug: url.delete_prefix("https://www.linkedin.com/in/"), name: text_of(record["name"]),
              headline: text_of(record["position"]), location: text_of(record.dig("location", "linkedinText")),
              photo_url: (text_of(record["photo"]) if record["photo"].to_s.start_with?("https://")))
  end

  def self.text_of(value) = (value.squish.presence if value.is_a?(String))
  private_class_method :text_of
end
