require "capybara/cuprite"

# System specs drive headless Chrome over CDP, so no chromedriver is needed.
# BROWSER_PATH points Cuprite at a Chrome binary when it isn't found on its own.
# Rails registers the :cuprite driver itself from driven_by, so the options go there.
CUPRITE_OPTIONS = {
  headless: !ENV["HEADFUL"], process_timeout: 20,
  browser_options: { "no-sandbox" => nil }
}.freeze

RSpec.configure do |config|
  # The browser and the app server talk over localhost; everything else stays blocked.
  config.around(:each, type: :system) do |example|
    WebMock.disable_net_connect!(allow_localhost: true)
    driven_by :cuprite, screen_size: [ 1400, 1000 ], options: CUPRITE_OPTIONS.dup
    # Times are made in the zone pages show them in (Settings' default), so a spec reads as it writes.
    Time.use_zone(Setting.current.time_zone) { example.run }
  ensure
    WebMock.disable_net_connect!
  end
end
