module ApplicationHelper
  # A saved key or password is never shown again, only replaced (Settings and the setup checklist).
  def secret_placeholder(saved, unsaved) = saved ? "Saved. Type a new one to replace it." : unsaved

  # The block's button for action, one of Demo::NOT_AVAILABLE, or "Not available in demo" in its
  # place while the Demo runs (onboarding spec, section 8).
  def outside_demo(action, &)
    Demo.allows?(action) ? capture(&) : render("layouts/not_in_demo")
  end

  # Up to two initials of a name, standing in for a person's photo: a Contact's on an Interview row,
  # or the owner's in Settings.
  def initials_of(name) = name.to_s.split(/[\s.@_-]+/).compact_blank.map { _1[0] }.join.first(2).upcase
end
