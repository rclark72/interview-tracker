require_relative "codespace"
require_relative "preflight"

# Runs bin/dev for bin/setup and passes its output on. Once the web server
# answers and the startup output has gone quiet for `settle` seconds, it prints
# where to go next, so that is the last line on screen until the first request.
class DevServer
  # url is where the browser reaches the app: the forwarded address in a
  # GitHub Codespace, otherwise localhost.
  def initialize(command:, port:, out: $stdout, settle: 2, answering: Preflight.method(:answering?),
                 url: Codespace.url(port) || "http://localhost:#{port}")
    @command = Array(command)
    @port = port
    @url = url
    @out = out
    @settle = settle
    @answering = answering
    @lock = Mutex.new
  end

  # The server's exit status.
  def run
    reader, writer = IO.pipe
    pid = Process.spawn(*@command, out: writer, err: writer)
    writer.close
    interrupt = trap("INT") { } # Ctrl-C reaches the server as well; wait for it to stop.
    terminate = trap("TERM") { Process.kill("TERM", pid) }

    @last_output = now
    copier = Thread.new { reader.each_line { |line| say(line) } }
    announcer = Thread.new { announce_when_ready }
    _, status = Process.wait2(pid)
    announcer.kill
    copier.join(2) # A process the server left behind may hold the pipe open.
    status.exitstatus || 1
  ensure
    reader&.close
    trap("INT", interrupt) if interrupt
    trap("TERM", terminate) if terminate
  end

  private

  def announce_when_ready
    sleep 0.2 until @answering.call(@port)
    sleep 0.2 until now - @lock.synchronize { @last_output } >= @settle
    say("\nOpen #{@url} to set up your tracker.\n")
  end

  def say(text)
    @lock.synchronize do
      @out.write(text)
      @out.flush
      @last_output = now
    end
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
