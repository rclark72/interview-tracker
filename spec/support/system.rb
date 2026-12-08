require "capybara/cuprite"

# System specs drive headless Chrome over CDP with Cuprite, so no chromedriver is needed. Chrome
# is found on its own; set BROWSER_PATH to use another Chrome or Chromium.
RSpec.configure do |config|
  config.before(:each, type: :system) do
    # The browser talks to the app's own test server on localhost; everything else stays blocked.
    WebMock.disable_net_connect!(allow_localhost: true)
    driven_by :cuprite, screen_size: [ 1600, 1000 ],
                        options: { process_timeout: 20, browser_options: { "no-sandbox" => nil } }
  end

  config.after(:each, type: :system) do
    WebMock.disable_net_connect!
  end
end
