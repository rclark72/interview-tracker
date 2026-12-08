# Runs the app's own code over the owner's labelled sample set (spec section 13), started by
# `bin/rails replay`: Replay::FullRun in an empty throwaway database (Replay::ThrowawayDatabase),
# or Replay::PrefilterOnly with --prefilter-only.
module Replay
  class Error < StandardError; end
end
