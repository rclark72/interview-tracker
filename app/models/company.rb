class Company < ApplicationRecord
  include HasEmailDomains

  has_many :opportunities, dependent: :restrict_with_error
  has_many :contacts, as: :employer, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy

  validates :name, presence: true

  def self.named(name)
    where("lower(name) = ?", name.to_s.squish.downcase).first
  end

  # The owner corrects the name. It changes on every Opportunity at this Company. Another
  # Company already called that is the same one, so it is merged instead.
  def rename_by_hand!(name)
    name = name.to_s.squish
    other = Company.named(name)
    if other && other != self
      errors.add(:name, "is taken by another Company: merge with it instead")
      raise ActiveRecord::RecordInvalid, self
    end

    update!(name:)
  end
end
