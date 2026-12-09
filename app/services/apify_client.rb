require "net/http"

# The one place the app talks to Apify (docs/contact-profiles-spec.md section 2), as LlmClient is
# for the LLM. Every actor call is a run, never the one-shot run-sync-get-dataset-items, which stops
# at 300 s and gives no run id to delete: start it, wait on it up to WAIT_LIMIT, read its dataset,
# then delete it, since Apify keeps runs for months and "Not them" must delete for good (ADR 0003).
class ApifyClient
  API = "https://api.apify.com/v2".freeze
  # harvestapi's actors, which need no LinkedIn login or cookies (ADR 0003).
  SEARCH_ACTOR = "CP1SVZfEwWflrmWCX".freeze  # harvestapi/linkedin-profile-search-by-name
  PROFILE_ACTOR = "LpVuK3Zozwuipa5bp".freeze # harvestapi/linkedin-profile-scraper

  # How long one call waits on its run in all (spec's call: real runs took 2 to 8 s).
  WAIT_LIMIT = 3.minutes
  # Apify's longest wait on one request (https://docs.apify.com/api/v2/act-runs-post).
  WAIT_FOR_FINISH = 60
  TIMEOUT = 10
  MEMORY_LIMIT = "actor-memory-limit-exceeded".freeze
  FINISHED = %w[SUCCEEDED FAILED TIMED-OUT ABORTED].freeze

  # A call that failed, on one of two paths. The key is to blame for a wrong key or no credit left
  # (KEY_FAILURES), which marks it failing (ApifyKey#refused!) before this is raised; blamed? tells
  # whether it was put down to the saved key. Anything else is :couldnt_reach_linkedin, which may
  # pass on its own. key_digest tells which key made the call (Failed.digest), without keeping the
  # key in an error that may be logged.
  class Failed < StandardError
    KINDS = %i[wrong_key no_credit couldnt_reach_linkedin].freeze
    KEY_FAILURES = %i[wrong_key no_credit].freeze

    attr_reader :kind, :key_digest
    attr_writer :blamed

    def self.digest(key) = Digest::SHA256.hexdigest(key.to_s)

    def initialize(message, kind:, key_digest: nil)
      raise ArgumentError, "unknown Apify failure kind #{kind}" unless KINDS.include?(kind)

      super(message)
      @kind = kind
      @key_digest = key_digest
    end

    def blamed? = !!@blamed

    # :wrong_key or :no_credit when the key is to blame, else nil.
    def key_failure = (kind if KEY_FAILURES.include?(kind))
  end

  def initialize(setting: Setting.current, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @setting = setting
    @clock = clock
  end

  # Runs actor on input and returns its dataset's items: an empty one is not an error. Raises
  # Failed for anything else.
  def run(actor, input)
    deadline = @clock.call + WAIT_LIMIT.to_i
    run = request(:post, "/acts/#{actor}/runs?waitForFinish=#{WAIT_FOR_FINISH}", body: input.to_json)
    run = wait(run, deadline) until FINISHED.include?(run.fetch("status"))
    unless run.fetch("status") == "SUCCEEDED"
      delete(run)
      raise couldnt_reach("Apify run #{run.fetch("id")} ended #{run.fetch("status")}")
    end

    begin
      request(:get, "/datasets/#{run.fetch("defaultDatasetId")}/items?clean=true")
    ensure
      delete(run)
    end
  rescue *NetworkErrors => error
    raise couldnt_reach("#{error.class}: #{error.message}")
  rescue Failed => failure
    failure.blamed = ApifyKey.new(@setting).refused!(failure)
    raise
  end

  private

  # Waits on the run once more, for no longer than is left before deadline, so the call waits
  # WAIT_LIMIT in all. Once none is left the run is aborted, so it stops costing, and the call fails.
  def wait(run, deadline)
    seconds = [ WAIT_FOR_FINISH, (deadline - @clock.call).floor ].min
    return request(:get, "/actor-runs/#{run.fetch("id")}?waitForFinish=#{seconds}") if seconds.positive?

    abort(run)
    raise couldnt_reach("Apify run #{run.fetch("id")} still #{run.fetch("status")} after #{WAIT_LIMIT.inspect}")
  end

  # A run that can't be aborted or deleted is logged and doesn't fail the call. A run still going
  # can't be deleted (https://docs.apify.com/api/v2/actor-run-delete), so an aborted run stays on
  # Apify until its plan's retention ends.
  def abort(run) = tidy(run) { request(:post, "/actor-runs/#{_1}/abort") }
  def delete(run) = tidy(run) { request(:delete, "/actor-runs/#{_1}") }

  def tidy(run)
    yield run.fetch("id")
  rescue Failed, *NetworkErrors => error
    Rails.logger.warn("Couldn't tidy up Apify run #{run.fetch("id")}: #{error.message}")
  end

  def couldnt_reach(message) = Failed.new(message, kind: :couldnt_reach_linkedin)

  # The response's data, or the whole body when it has none (a dataset's items).
  def request(method, path, body: nil)
    uri = URI.parse("#{API}#{path}")
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT,
                                                   read_timeout: WAIT_FOR_FINISH + TIMEOUT) do |http|
      http.send_request(method.to_s.upcase, uri.request_uri, body, headers)
    end
    raise failure(response) unless response.is_a?(Net::HTTPSuccess)
    return if response.body.blank?

    parsed = JSON.parse(response.body)
    parsed.is_a?(Hash) && parsed.key?("data") ? parsed["data"] : parsed
  end

  # Which path an error response takes (section 2): a 401, or a 402 for anything but the memory
  # limit (credit or plan limit), is the key's fault; the rest may pass on their own.
  def failure(response)
    error = error_of(response)
    kind = { 401 => :wrong_key, 402 => (error["type"] == MEMORY_LIMIT ? :couldnt_reach_linkedin : :no_credit) }
             .fetch(response.code.to_i, :couldnt_reach_linkedin)
    Failed.new("Apify answered #{response.code} #{error["type"]}: #{error["message"]}".squish,
               kind:, key_digest: Failed.digest(@setting.apify_api_key))
  end

  # Apify's { "error": { "type", "message" } } (https://docs.apify.com/api/v2, "Errors"), or {}.
  def error_of(response)
    error = JSON.parse(response.body.to_s)["error"]
    error.is_a?(Hash) ? error : {}
  rescue JSON::ParserError, TypeError, NoMethodError
    {}
  end

  def headers
    { "Authorization" => "Bearer #{@setting.apify_api_key}", "Content-Type" => "application/json" }
  end
end
