class HomeController < ApplicationController
  def show
    @home = HomePage.new
  end
end
