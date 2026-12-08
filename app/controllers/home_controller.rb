class HomeController < ApplicationController
  def show
    @week = WeekStrip.new
    @board = StageBoard.new
    @review = ReviewList.new
  end
end
