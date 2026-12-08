module ApplicationHelper
  # A saved key or password is never shown again, only replaced (Settings and the setup checklist).
  def secret_placeholder(saved, unsaved) = saved ? "Saved. Type a new one to replace it." : unsaved

  # The block's button, or "Not available in demo" in its place while the Demo runs: Test
  # connection, Send on, Look up again and Add Inbox reach outside this computer, which the Demo
  # never does (onboarding spec, section 8).
  def outside_demo(&)
    demo? ? render("layouts/not_in_demo") : capture(&)
  end
end
