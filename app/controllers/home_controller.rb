class HomeController < ApplicationController
  def show
    @week = WeekStrip.new
    @board = StageBoard.new
  end
end
