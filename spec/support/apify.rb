# Stubs Apify's HTTP API with WebMock (docs/contact-profiles-spec.md sections 2 and 12): the key
# test's two free calls, and actor runs that start, finish, give their items and are deleted. The
# error fixtures are written by hand from Apify's docs, each with its URL beside it. Apify's errors
# all share one body, { "error": { "type", "message" } } (https://docs.apify.com/api/v2, "Errors").
module ApifySpecHelpers
  API = "https://api.apify.com/v2".freeze
  KEY = "apify_api_spec".freeze
  RUN_ID = "SpecRun0000000001".freeze
  DATASET_ID = "SpecDataset000001".freeze

  def apify_setting(key: KEY)
    Setting.current.tap { _1.update!(apify_api_key: key) }
  end

  # The key test's two calls (https://docs.apify.com/api/v2/users-me-get,
  # https://docs.apify.com/api/v2/users-me-limits-get): the account, and this month's limit and
  # spend in USD.
  def stub_apify_key_test(limit: 5.0, spent: 1.25)
    stub_request(:get, "#{API}/users/me").to_return(**apify_json(200, data: { id: "SpecUser", username: "spec-owner" }))
    stub_request(:get, "#{API}/users/me/limits")
      .to_return(**apify_json(200, data: { limits: { maxMonthlyUsageUsd: limit }, current: { monthlyUsageUsd: spent } }))
  end

  # An actor run that succeeds on its first poll and gives items, and its deletion
  # (https://docs.apify.com/api/v2/act-runs-post, .../actor-run-get, .../dataset-items-get,
  # .../actor-run-delete).
  def stub_apify_run(actor, items)
    stub_apify_start(actor, "RUNNING")
    stub_apify_poll("SUCCEEDED")
    stub_request(:get, "#{API}/datasets/#{DATASET_ID}/items").with(query: hash_including({}))
      .to_return(**apify_json(200, items))
    stub_apify_delete
  end

  def stub_apify_search(records) = stub_apify_run(ApifyClient::SEARCH_ACTOR, records)

  # A full-profile run giving record, or no items when record is nil (a profile that's gone).
  def stub_apify_profile(record) = stub_apify_run(ApifyClient::PROFILE_ACTOR, [ record ].compact)

  # The one record of a scrubbed fixture in spec/fixtures/files/apify/ (spec section 12), such as
  # "a-full-profile", as Apify gives it, to edit freely.
  def apify_record(name) = JSON.parse(file_fixture("apify/#{name}.json").read).first

  # The photo a record's profilePicture links to, at url (on example.com in the fixtures).
  def stub_profile_photo(url, body: PHOTO, content_type: "image/jpeg")
    stub_request(:get, url).to_return(status: 200, headers: { "Content-Type" => content_type }, body:)
  end

  # A few bytes standing in for a JPEG.
  PHOTO = "\xFF\xD8\xFF\xE0spec photo\xFF\xD9".b.freeze

  # One of the ways an actor call fails, for actor.
  def stub_apify_failure(failure, actor: ApifyClient::PROFILE_ACTOR)
    case failure
    when :wrong_key, :no_credits, :memory_limit, :rate_limited
      stub_request(:post, "#{API}/acts/#{actor}/runs").with(query: hash_including({}))
        .to_return(**APIFY_ERRORS.fetch(failure))
    # https://docs.apify.com/api/v2/actor-run-get: a run's status ends TIMED-OUT when it ran past
    # its own timeout.
    when :timed_out
      stub_apify_start(actor, "RUNNING")
      stub_apify_poll("TIMED-OUT")
      stub_apify_delete
    # https://docs.apify.com/api/v2/actor-run-get and .../actor-run-abort-post: a run still RUNNING
    # after every wait, then aborted, which answers with the run ABORTING.
    when :still_running
      stub_apify_start(actor, "RUNNING")
      stub_apify_poll("RUNNING")
      stub_request(:post, "#{API}/actor-runs/#{RUN_ID}/abort").to_return(**apify_json(200, data: apify_run("ABORTING")))
    # https://docs.apify.com/api/v2/act-runs-post never answers: the connection fails first.
    when :no_network
      stub_request(:post, "#{API}/acts/#{actor}/runs").with(query: hash_including({})).to_raise(SocketError.new("getaddrinfo failed"))
    else raise ArgumentError, "unknown Apify failure #{failure}"
    end
  end

  # Error responses, hand-written from Apify's docs.
  APIFY_ERRORS = {
    # https://docs.apify.com/api/v2/actor-run-sync-get-dataset-items-post (401 example): a bad or
    # revoked token.
    wrong_key: { status: 401, error: { type: "user-or-token-not-found",
                                       message: "User was not found or authentication token is not valid" } },
    # https://docs.apify.com/api/v2/actor-run-sync-get-dataset-items-post (402: "plan limit hit,
    # insufficient usage for a paid Actor"). The docs give no type for running out of credit, so
    # this one, and its message, are ours: any 402 but the memory limit is the key's fault.
    no_credits: { status: 402, error: { type: "not-enough-usage-to-run-paid-actor",
                                       message: "You have reached your monthly usage limit." } },
    # https://docs.apify.com/api/v2/actor-run-sync-get-dataset-items-post (402 example): too many
    # runs at once for the account's memory, which passes on its own.
    memory_limit: { status: 402, error: { type: "actor-memory-limit-exceeded",
                                          message: "By launching this job you will exceed the memory limit of 8192MB " \
                                                   "for all your Actor runs and builds (currently used: 8192MB, requested: 256MB)." } },
    # https://docs.apify.com/api/v2 ("Errors", and "Rate limiting"): 429 rate-limit-exceeded.
    rate_limited: { status: 429, error: { type: "rate-limit-exceeded",
                                          message: "You have exceeded the rate limit of 60 requests per second" } }
  }.transform_values { |fixture| { status: fixture[:status], headers: { "Content-Type" => "application/json" },
                                   body: { error: fixture[:error] }.to_json } }.freeze

  # The key test's account call refused (https://docs.apify.com/api/v2/users-me-get: 401).
  def stub_apify_key_test_refused
    stub_request(:get, "#{API}/users/me").to_return(**APIFY_ERRORS.fetch(:wrong_key))
  end

  def expect_apify_run_deleted
    expect(WebMock).to have_requested(:delete, "#{API}/actor-runs/#{RUN_ID}")
  end

  private

  def apify_run(status) = { id: RUN_ID, status:, defaultDatasetId: DATASET_ID }

  def stub_apify_start(actor, status)
    stub_request(:post, "#{API}/acts/#{actor}/runs").with(query: hash_including({}))
      .to_return(**apify_json(201, data: apify_run(status)))
  end

  def stub_apify_poll(status)
    stub_request(:get, "#{API}/actor-runs/#{RUN_ID}").with(query: hash_including({}))
      .to_return(**apify_json(200, data: apify_run(status)))
  end

  # https://docs.apify.com/api/v2/actor-run-delete: 204, no content.
  def stub_apify_delete
    stub_request(:delete, "#{API}/actor-runs/#{RUN_ID}").to_return(status: 204)
  end

  def apify_json(status, body) = { status:, headers: { "Content-Type" => "application/json" }, body: body.to_json }
end

RSpec.configure { |config| config.include ApifySpecHelpers }
