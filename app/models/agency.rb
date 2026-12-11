class Agency < ApplicationRecord
  include HasEmailDomains
  include Mergeable
  include HasSuggestedChanges
  include OrganizationName

  has_many :opportunities, dependent: :restrict_with_error
  has_many :contacts, as: :employer, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy

  validates :name, presence: true

  # Merged-away Agencies are kept for Undo (ADR 0004) but never found by name.
  def self.named(name) = unmerged.scoping { super }

  def display_name = name
end
