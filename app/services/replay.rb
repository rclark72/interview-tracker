# Runs the app's own code over the owner's labelled sample set (spec section 13), started by
# `bin/rails replay`. So far only --prefilter-only exists: Replay::PrefilterOnly.
module Replay
  class Error < StandardError; end
end
