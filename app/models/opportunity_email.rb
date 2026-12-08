class OpportunityEmail < ApplicationRecord
  belongs_to :opportunity
  belongs_to :email

  validates :email_id, uniqueness: { scope: :opportunity_id }
end
