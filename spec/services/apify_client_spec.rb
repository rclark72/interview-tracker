require "rails_helper"

RSpec.describe ApifyClient do
  let(:actor) { ApifyClient::PROFILE_ACTOR }
  let(:input) { { queries: [ "https://www.linkedin.com/in/fixture-spec" ] } }
  let(:record) { { "firstName" => "Ada", "lastName" => "Fixture" } }

  def client(setting: apify_setting, **options) = described_class.new(setting:, **options)

  it "starts a run with the saved key, reads its dataset, then deletes the run" do
    stub_apify_run(actor, [ record ])

    expect(client.run(actor, input)).to eq([ record ])

    expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/acts/#{actor}/runs")
      .with(query: { "waitForFinish" => "60" }, body: input.to_json, headers: { "Authorization" => "Bearer #{ApifySpecHelpers::KEY}" })
    expect(WebMock).to have_requested(:get, "#{ApifySpecHelpers::API}/actor-runs/#{ApifySpecHelpers::RUN_ID}")
      .with(query: { "waitForFinish" => "60" })
    expect_apify_run_deleted
  end

  describe "a failure the key is to blame for" do
    it "marks the key failing on a 401" do
      setting = apify_setting
      stub_apify_failure(:wrong_key)

      expect { client(setting:).run(actor, input) }
        .to raise_error(described_class::Failed) { expect(_1).to have_attributes(key_failure: :wrong_key, blamed?: true) }
      expect(ApifyKey.new(setting.reload)).to have_attributes(failing?: true, failure: :wrong_key)
    end
  end

  it "marks the key failing on a 402 for credit or plan limit" do
    setting = apify_setting
    stub_apify_failure(:no_credits)

    expect { client(setting:).run(actor, input) }
      .to raise_error(described_class::Failed) { expect(_1).to have_attributes(key_failure: :no_credits, blamed?: true) }
    expect(ApifyKey.new(setting.reload).failure).to eq(:no_credits)
  end

  it "doesn't blame a key saved since the call was made" do
    setting = apify_setting
    stub_request(:post, %r{/acts/#{actor}/runs}).to_return do
      Setting.current.update!(apify_api_key: "apify_api_newer")
      ApifySpecHelpers::APIFY_ERRORS.fetch(:wrong_key)
    end

    expect { client(setting:).run(actor, input) }.to raise_error(described_class::Failed) { expect(_1.blamed?).to be(false) }
    expect(ApifyKey.new(Setting.current)).not_to be_failing
  end

  describe "couldn't reach LinkedIn" do
    {
      "a 402 for the memory limit" => :memory_limit,
      "a 429" => :rate_limited,
      "a run that ends TIMED-OUT" => :timed_out,
      "a run still going at the limit" => :still_running,
      "no network" => :no_network
    }.each do |name, failure|
      it "leaves the key working on #{name}" do
        setting = apify_setting
        stub_apify_failure(failure)
        # Each wait on the run takes a minute.
        now = 0
        clock = -> { now += 60 }

        expect { client(setting:, clock:).run(actor, input) }
          .to raise_error(described_class::Failed) { expect(_1).to have_attributes(kind: :couldnt_reach_linkedin, key_failure: nil) }
        expect(ApifyKey.new(setting.reload)).to have_attributes(saved?: true, failing?: false)
      end
    end

    it "deletes a run that ended without succeeding" do
      apify_setting
      stub_apify_failure(:timed_out)

      expect { client.run(actor, input) }.to raise_error(described_class::Failed)
      expect_apify_run_deleted
      expect(WebMock).not_to have_requested(:get, %r{/datasets/})
    end

    it "stops waiting on a run still going at the limit, and aborts it" do
      apify_setting
      stub_apify_failure(:still_running)
      now = 0
      clock = -> { now += 60 }

      expect { client(clock:).run(actor, input) }.to raise_error(described_class::Failed, /still RUNNING/)
      # The clock moves a minute each time it is read, starting the run included: it waits twice, at
      # 1 and 2 minutes in, then the 3 minutes are up.
      expect(WebMock).to have_requested(:get, %r{/actor-runs/#{ApifySpecHelpers::RUN_ID}}).twice
      expect(WebMock).to have_requested(:post, "#{ApifySpecHelpers::API}/actor-runs/#{ApifySpecHelpers::RUN_ID}/abort")
    end

    it "never waits on a run longer than 3 minutes in all" do
      apify_setting
      stub_apify_failure(:still_running)
      # Each request takes as long as Apify was asked to wait, plus a second.
      now = 0
      waits = []
      WebMock.after_request do |request|
        wait = request.uri.query_values.to_h.fetch("waitForFinish", "0").to_i
        waits << wait
        now += wait + 1
      end

      expect { client(clock: -> { now }).run(actor, input) }.to raise_error(described_class::Failed, /still RUNNING/)
      # 178 seconds of waiting, the last wait cut to what was left, then the abort.
      expect(waits).to eq([ 60, 60, 58, 0 ])
    ensure
      WebMock::CallbackRegistry.reset
    end
  end

  it "deletes a run that succeeded when its dataset can't be read" do
    apify_setting
    stub_apify_run(actor, [ record ])
    stub_request(:get, %r{/datasets/#{ApifySpecHelpers::DATASET_ID}/items}).to_return(status: 500)

    expect { client.run(actor, input) }.to raise_error(described_class::Failed) { expect(_1.kind).to eq(:couldnt_reach_linkedin) }
    expect_apify_run_deleted
  end

  it "doesn't fail the call when the run can't be deleted" do
    apify_setting
    stub_apify_run(actor, [ record ])
    stub_request(:delete, "#{ApifySpecHelpers::API}/actor-runs/#{ApifySpecHelpers::RUN_ID}").to_return(status: 500)
    allow(Rails.logger).to receive(:warn)

    expect(client.run(actor, input)).to eq([ record ])
    expect(Rails.logger).to have_received(:warn).with(/#{ApifySpecHelpers::RUN_ID}/)
  end

  it "gives an empty dataset as no items" do
    apify_setting
    stub_apify_search([])

    expect(client.run(ApifyClient::SEARCH_ACTOR, { firstName: "Ada", lastName: "Fixture" })).to eq([])
  end
end
