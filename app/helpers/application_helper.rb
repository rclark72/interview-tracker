module ApplicationHelper
  # A saved key or password is never shown again, only replaced (Settings and the setup checklist).
  def secret_placeholder(saved, unsaved) = saved ? "Saved. Type a new one to replace it." : unsaved

  # The block's button for action, one of Demo::NOT_AVAILABLE, or "Not available in demo" in its
  # place while the Demo runs (onboarding spec, section 8).
  def outside_demo(action, &)
    Demo.allows?(action) ? capture(&) : render("layouts/not_in_demo")
  end
end
