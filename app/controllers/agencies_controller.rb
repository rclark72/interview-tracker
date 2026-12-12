# An Agency's name, edited from the Company panel of an Opportunity (RenamesByHand).
class AgenciesController < ApplicationController
  include RenamesByHand

  private

  def rename_scope = Agency.unmerged
end
