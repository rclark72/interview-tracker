# Where an Opportunity stands. The open Stages run in order; Rejected and Withdrawn are final;
# Ghosted is entered when the Quiet period runs out and left for the Stage it came from.
module Stage
  OPEN = %w[prospect applied screening interviewing offer].freeze
  FINAL = %w[rejected withdrawn].freeze
  GHOSTED = "ghosted"
  ALL = (OPEN + FINAL + [ GHOSTED ]).freeze

  # Open Stages that can run out of Quiet period. A Prospect waits on the owner, not the other side.
  CAN_GO_QUIET = (OPEN - [ "prospect" ]).freeze

  module_function

  def final?(stage)
    FINAL.include?(stage.to_s)
  end

  def open?(stage)
    OPEN.include?(stage.to_s)
  end

  # Whether an Email can move an Opportunity from one open Stage to another: only forward, to any
  # later open Stage, or to a final Stage.
  def forward?(from, to)
    from, to = from.to_s, to.to_s
    return false unless open?(from)
    return true if final?(to)

    open?(to) && OPEN.index(to) > OPEN.index(from)
  end
end
