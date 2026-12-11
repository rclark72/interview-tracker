# A Company's name, edited from the Company panel of an Opportunity (RenamesByHand).
class CompaniesController < ApplicationController
  include RenamesByHand

  private

  def rename_scope = Company.unmerged
end
