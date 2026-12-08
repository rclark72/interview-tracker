# How far the owner has got with first-run setup (onboarding spec, sections 3 and 4).
class Setting
  module SetupProgress
    extend ActiveSupport::Concern

    # First run shows until setup finishes or the Demo is loaded, and only on an empty tracker.
    def first_run? = setup_finished_at.nil? && !demo_loaded? && self.class.tracker_empty?

    class_methods do
      # No Opportunities and no Inbox with mail read. An Inbox with a saved password and no mail
      # read still counts as empty. Every Email belongs to an Inbox.
      def tracker_empty? = !Opportunity.exists? && !Email.exists?
    end
  end
end
