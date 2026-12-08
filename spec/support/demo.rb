# Puts the tracker in the Demo the way "Try it with demo data" does (Demo.start!), but with none of
# its data, so a spec adds only what it needs. Like the real one, it only starts on an empty
# tracker before setup finishes: start it before making anything else.
module DemoSpecHelpers
  def start_demo(time_zone: "America/Chicago")
    Demo.start!(time_zone:, loader: ->(**) { }) or raise "The Demo only starts on an empty tracker before setup finishes"
  end
end

RSpec.configure { |config| config.include DemoSpecHelpers }
