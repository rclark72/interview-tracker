class Company < ApplicationRecord
  include HasEmailDomains

  has_many :opportunities, dependent: :restrict_with_error
  has_many :contacts, as: :employer, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy

  validates :name, presence: true
end
