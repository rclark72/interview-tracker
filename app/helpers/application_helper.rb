module ApplicationHelper
  # A saved key or password is never shown again, only replaced (Settings and the setup checklist).
  def secret_placeholder(saved, unsaved) = saved ? "Saved. Type a new one to replace it." : unsaved
end
