# A move of an Opportunity to a new Stage. The Opportunity's history is the list of these.
# The first one, with no from Stage, records how the Opportunity started.
class StageChange < ApplicationRecord
  CAUSES = { email: "email", by_hand: "by_hand", quiet_period: "quiet_period" }.freeze

  belongs_to :opportunity
  belongs_to :email, optional: true

  enum :cause, CAUSES, validate: true

  validates :to_stage, inclusion: { in: Stage::ALL }
  validates :from_stage, inclusion: { in: Stage::ALL }, allow_nil: true
  validates :changed_at, presence: true
  validates :email, presence: true, if: :email?
  validates :email, absence: true, unless: :email?

  scope :in_order, -> { order(:changed_at, :id) }

  def readonly?
    persisted? && !destroyed_by_association
  end
end
