# The welcome a newcomer on an empty tracker lands on: what the tracker does, what setting it up
# needs, and the two ways in (onboarding spec, section 4).
class WelcomesController < ApplicationController
  skip_before_action :open_welcome_on_first_run
  before_action :open_tracker_in_demo

  def show
  end
end
