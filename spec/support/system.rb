require "capybara/cuprite"

# System specs drive headless Chrome over CDP, so no chromedriver is needed.
# BROWSER_PATH points Cuprite at a Chrome binary when it isn't found on its own.
Capybara.register_driver(:cuprite) do |app|
  Capybara::Cuprite::Driver.new(
    app, window_size: [ 1400, 1000 ], headless: !ENV["HEADFUL"], process_timeout: 20,
    browser_options: { "no-sandbox" => nil }
  )
end

RSpec.configure do |config|
  # The browser and the app server talk over localhost; everything else stays blocked.
  config.around(:each, type: :system) do |example|
    WebMock.disable_net_connect!(allow_localhost: true)
    driven_by :cuprite
    example.run
  ensure
    WebMock.disable_net_connect!
  end
end
