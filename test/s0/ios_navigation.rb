# frozen_string_literal: true

require "selenium-webdriver"
require "uri"

origin = ENV.fetch("RELAYMILL_BROWSER_ORIGIN")
abort "A loopback host is required" unless URI(origin).host == "127.0.0.1"
options = Selenium::WebDriver::Safari::Options.new(platform_name: "iOS")
options.add_option("safari:useSimulator", true)
options.add_option("safari:deviceUDID", ENV.fetch("RELAYMILL_SIMULATOR_UDID"))
driver = Selenium::WebDriver.for(:safari, options: options)

begin
  wait = Selenium::WebDriver::Wait.new(timeout: 10)
  driver.navigate.to("#{origin}/admin")
  # Submit the real CSRF-protected form without invoking the iOS password keyboard.
  driver.execute_script(<<~JS, ENV.fetch("RELAYMILL_BROWSER_PASSWORD"))
    document.querySelector("input[name=email_address]").value = "operator@example.test";
    const input = document.querySelector("input[name=password]");
    input.value = arguments[0];
    input.form.requestSubmit();
  JS
  wait.until { driver.find_element(css: "a[href='/']").displayed? }
  driver.find_element(css: "a[href='/']").send_keys(:return)

  toggle = lambda do |selector|
    button = wait.until { driver.find_element(css: selector) }
    driver.execute_script(<<~JS, button)
      const button = arguments[0];
      button.s0Changes = 0;
      new MutationObserver(records => { button.s0Changes += records.length })
        .observe(button, {attributes: true, attributeFilter: ["aria-expanded"]});
    JS
    %w[true false].each_with_index do |expected, i|
      button.send_keys(:return)
      wait.until { button.attribute("aria-expanded") == expected }
      count = driver.execute_script("return arguments[0].s0Changes", button)
      raise "Unexpected transition count on #{selector}: #{count}" unless count == i + 1
    end
  end

  3.times do
    wait.until { URI(driver.current_url).path == "/" }
    toggle.call("button[aria-controls=connection-details]")
    driver.find_element(css: "a[href='/admin']").send_keys(:return)
    wait.until { URI(driver.current_url).path.match?(%r{\A/admin/?\z}) }
    toggle.call("[data-raa-menu-target=toggle]")
    driver.find_element(css: "a[href='/']").send_keys(:return)
  end
  wait.until { driver.find_element(css: "#connection-details") }
  viewport = driver.execute_script("return [innerWidth, innerHeight, navigator.maxTouchPoints]")
  raise "Expected a touch viewport" unless viewport.last.positive? && viewport.first < 768
  puts "iOS Simulator Safari #{driver.capabilities.browser_version}, #{viewport[0]}x#{viewport[1]}: 3 round trips, 12 single-action keyboard transitions"
rescue StandardError
  warn "Safari stopped at #{URI(driver.current_url).path} (#{driver.title})"
  raise
ensure
  driver.quit
end
