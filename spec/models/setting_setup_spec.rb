require "rails_helper"

# First run shows only on an empty tracker (onboarding spec, section 3).
RSpec.describe Setting, "setup progress" do
  describe ".tracker_empty?" do
    it "is empty with no Opportunities and no mail read" do
      expect(Setting.tracker_empty?).to be(true)
    end

    it "is still empty with an Inbox that has a saved password and no mail read" do
      Inbox.create!(provider: :gmail, address: "owner@gmail.com", app_password: "abcd efgh ijkl mnop")

      expect(Setting.tracker_empty?).to be(true)
    end

    it "isn't empty once an Inbox has mail read" do
      Email.create!(email_attributes)

      expect(Setting.tracker_empty?).to be(false)
    end

    it "isn't empty once an Inbox has had a folder read, even with no Email stored" do
      inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.com", app_password: "abcd efgh ijkl mnop")
      inbox.mailbox_cursors.create!(mailbox: "[Gmail]/All Mail", uidvalidity: 1, last_uid: 0)

      expect(Setting.tracker_empty?).to be(false)
    end

    it "isn't empty once an Inbox's Backfill has finished, even with its cursors gone" do
      Inbox.create!(provider: :gmail, address: "owner@gmail.com", app_password: "abcd efgh ijkl mnop", backfilled_at: 1.day.ago)

      expect(Setting.tracker_empty?).to be(false)
    end

    it "isn't empty with an Opportunity" do
      Opportunity.start!(role_title: "Staff Engineer")

      expect(Setting.tracker_empty?).to be(false)
    end
  end
end
