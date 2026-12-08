module Replay
  # The synthetic set: made-up, labelled Emails to a made-up owner, committed in replay/synthetic/
  # in the samples' shape, replayed and scored apart from the owner's samples and marked synthetic
  # in saved runs (spec section 13). Their files are shown as synthetic/<file>.
  class SyntheticSamples < Samples
    DIR = Rails.root.join("replay/synthetic").to_s
    # The made-up owner the synthetic Emails are written to. Fixed, so their prepared text, and
    # with it the reuse of saved answers, doesn't depend on whose checkout replays them.
    OWNER = "alex@candidate.example".freeze

    def initialize(dir = DIR)
      super(dir, owner_addresses: [ OWNER ])
    end

    def synthetic? = true

    private

    def shown_file(file) = "synthetic/#{file}"
  end
end
