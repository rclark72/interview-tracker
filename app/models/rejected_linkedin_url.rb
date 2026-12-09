# A LinkedIn URL the owner said is not a Contact ("Not them"), never offered for that Contact again
# (docs/contact-profiles-spec.md section 4).
class RejectedLinkedinUrl < ApplicationRecord
  belongs_to :contact

  validates :linkedin_url, presence: true, uniqueness: { scope: :contact_id }
end
