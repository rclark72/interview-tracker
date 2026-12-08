class ContactAddress < ApplicationRecord
  belongs_to :contact

  normalizes :address, with: ->(address) { normalize(address) }

  validates :address, presence: true, uniqueness: true,
    format: { with: /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/, allow_blank: true }

  def self.normalize(address)
    address.to_s.strip.downcase
  end

  def domain
    address.split("@", 2).last
  end
end
