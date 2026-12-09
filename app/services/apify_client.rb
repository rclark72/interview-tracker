require "net/http"

# The one place the app talks to Apify (docs/contact-profiles-spec.md section 2), as LlmClient is
# for the LLM. Every actor call is a run, never the one-shot run-sync-get-dataset-items, which stops
# at 300 s and gives no run id to delete: start it, wait on it up to WAIT_LIMIT, read its dataset,
# then delete it, since Apify keeps runs for months and "Not them" must delete for good (ADR 0003).
# ApifyKeyTest makes its free calls through get.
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
  # (KEY_FAILURES), which marks it failing (KeyStatus#refused!) before run raises this; blamed? tells
  # whether it was put down to the saved key. Anything else is COULDNT_REACH_LINKEDIN, which may
  # pass on its own. key_digest tells which key made the call (Failed.digest), without keeping the
  # key in an error that may be logged. status is the HTTP status Apify answered with, or nil when
  # it couldn't be reached.
  class Failed < StandardError
    KEY_FAILURES = %i[wrong_key no_credits].freeze
    COULDNT_REACH_LINKEDIN = :couldnt_reach_linkedin
    KINDS = [ *KEY_FAILURES, COULDNT_REACH_LINKEDIN ].freeze

    attr_reader :kind, :key_digest, :status
    attr_writer :blamed

    def self.digest(key) = Digest::SHA256.hexdigest(key.to_s)

    def initialize(message, kind:, key_digest: nil, status: nil)
      raise ArgumentError, "unknown Apify failure kind #{kind}" unless KINDS.include?(kind)

      super(message)
      @kind = kind
      @key_digest = key_digest
      @status = status
    end

    def answered? = !status.nil?

    def blamed? = !!@blamed

    # :wrong_key or :no_credits when the key is to blame, else nil.
    def key_failure = (kind if KEY_FAILURES.include?(kind))

    # Why the key can't be used, as ApifyKey#refusal says it, once this has been put down to it.
    def refusal = (:failing if blamed?)
  end

  # Calls are made with key, or else with setting's saved key.
  def initialize(setting: Setting.current, key: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @setting = setting
    @key = key
    @clock = clock
  end

  # Runs actor on input and returns its dataset's items: an empty one is not an error. Raises
  # Failed for anything else.
  def run(actor, input)
    deadline = @clock.call + WAIT_LIMIT.to_i
    run = request(:post, "/acts/#{actor}/runs?waitForFinish=#{WAIT_FOR_FINISH}", body: input.to_json, wait: WAIT_FOR_FINISH)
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
  rescue Failed => failure
    failure.blamed = ApifyKey.new(@setting).refused!(failure)
    raise
  end

  # The data at path, for a call that starts no run. Raises Failed, and blames no key.
  def get(path) = request(:get, path)

  private

  # Waits on the run once more, for no longer than is left before deadline, so the call waits
  # WAIT_LIMIT in all. Once none is left the run is aborted, so it stops costing, and the call fails.
  def wait(run, deadline)
    seconds = [ WAIT_FOR_FINISH, (deadline - @clock.call).floor ].min
    return request(:get, "/actor-runs/#{run.fetch("id")}?waitForFinish=#{seconds}", wait: seconds) if seconds.positive?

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
  rescue Failed => error
    Rails.logger.warn("Couldn't tidy up Apify run #{run.fetch("id")}: #{error.message}")
  end

  def couldnt_reach(message) = Failed.new(message, kind: Failed::COULDNT_REACH_LINKEDIN)

  # The response's data, or the whole body when it has none (a dataset's items). wait is how long
  # Apify was asked to wait (waitForFinish) before it answers.
  def request(method, path, body: nil, wait: 0)
    uri = URI.parse("#{API}#{path}")
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: wait + TIMEOUT) do |http|
      http.send_request(method.to_s.upcase, uri.request_uri, body, headers)
    end
    raise failure(response) unless response.is_a?(Net::HTTPSuccess)
    return if response.body.blank?

    parsed = JSON.parse(response.body)
    parsed.is_a?(Hash) && parsed.key?("data") ? parsed["data"] : parsed
  rescue *NetworkErrors => error
    raise couldnt_reach("#{error.class}: #{error.message}")
  end

  # Which path an error response takes (section 2): a 401, or a 402 for anything but the memory
  # limit (credit or plan limit), is the key's fault; the rest may pass on their own.
  def failure(response)
    error = error_of(response)
    kind = { 401 => :wrong_key, 402 => (error["type"] == MEMORY_LIMIT ? :couldnt_reach_linkedin : :no_credits) }
             .fetch(response.code.to_i, :couldnt_reach_linkedin)
    said = [ [ "HTTP #{response.code}", error["type"] ].compact.join(" "), error["message"] ].compact.join(": ")
    Failed.new(said, kind:, key_digest: Failed.digest(key), status: response.code.to_i)
  end

  # Apify's { "error": { "type", "message" } } (https://docs.apify.com/api/v2, "Errors"), or {}.
  def error_of(response)
    error = JSON.parse(response.body.to_s)["error"]
    error.is_a?(Hash) ? error : {}
  rescue JSON::ParserError, TypeError, NoMethodError
    {}
  end

  def headers
    { "Authorization" => "Bearer #{key}", "Content-Type" => "application/json" }
  end

  def key = @key || @setting.apify_api_key
end
