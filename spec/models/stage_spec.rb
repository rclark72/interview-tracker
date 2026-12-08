require "rails_helper"

RSpec.describe Stage do
  describe ".forward?" do
    it "allows any later open Stage" do
      expect(Stage.forward?("applied", "screening")).to be(true)
      expect(Stage.forward?("applied", "interviewing")).to be(true)
    end

    it "allows a final Stage from any open Stage" do
      expect(Stage.forward?("prospect", "withdrawn")).to be(true)
      expect(Stage.forward?("offer", "rejected")).to be(true)
    end

    it "refuses moving back or staying put" do
      expect(Stage.forward?("interviewing", "screening")).to be(false)
      expect(Stage.forward?("applied", "applied")).to be(false)
    end

    it "refuses anything from a final Stage or Ghosted, and moving to Ghosted" do
      expect(Stage.forward?("rejected", "offer")).to be(false)
      expect(Stage.forward?("ghosted", "offer")).to be(false)
      expect(Stage.forward?("applied", "ghosted")).to be(false)
    end
  end
end
