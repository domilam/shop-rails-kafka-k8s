# Test de bout en bout contre l'application qui tourne (conteneur web) :
#   inscription -> email de confirmation (Mailpit) -> login -> enrôlement MFA -> login MFA -> commande API
# Usage : docker compose exec web bundle exec ruby script/smoke_test.rb
require "net/http"
require "json"
require "uri"
require "rotp"

BASE = URI(ENV.fetch("SMOKE_BASE_URL", "http://localhost:3000"))
MAILPIT = URI(ENV.fetch("SMOKE_MAILPIT_URL", "http://mailpit:8025"))
EMAIL = "smoke.#{Time.now.strftime('%Y%m%d%H%M%S')}@example.com"
PASSWORD = "smoke-test-password-#{rand(1000)}"

class Browser
  attr_reader :last

  def initialize = (@cookies = {})

  def get(path, headers = {}) = request(Net::HTTP::Get.new(path, headers))

  def post(path, form: nil, json: nil, headers: {})
    req = Net::HTTP::Post.new(path, headers)
    if json
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(json)
    else
      req.set_form_data(form)
    end
    request(req)
  end

  # Jeton global de la page (balise meta) : les jetons des formulaires sont liés à leur propre action
  def csrf(html) = html[/name="csrf-token" content="([^"]+)"/, 1]

  private

  def request(req)
    req["Cookie"] = @cookies.map { |k, v| "#{k}=#{v}" }.join("; ")
    req["User-Agent"] = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/140.0 Safari/537.36"
    @last = Net::HTTP.start(BASE.host, BASE.port) { |http| http.request(req) }
    Array(@last.get_fields("set-cookie")).each do |cookie|
      name, value = cookie.split(";").first.split("=", 2)
      @cookies[name] = value
    end
    @last
  end
end

def step(label)
  print "#{label.ljust(58, '.')} "
  result = yield
  puts "OK"
  result
rescue StandardError => e
  puts "FAILED\n  #{e.message}"
  exit 1
end

def check!(condition, message) = (raise message unless condition)

browser = Browser.new

step("Sign-up form") do
  page = browser.get("/account/sign_up").body
  browser.post("/account", form: {
    "authenticity_token" => browser.csrf(page),
    "customer[first_name]" => "Smoke", "customer[last_name]" => "Test", "customer[email]" => EMAIL,
    "customer[password]" => PASSWORD, "customer[password_confirmation]" => PASSWORD
  })
  check!(browser.last.is_a?(Net::HTTPRedirection), "expected redirect, got #{browser.last.code}")
end

confirmation_path = step("Confirmation email received in Mailpit") do
  message = nil
  10.times do
    list = JSON.parse(Net::HTTP.get(URI.join(MAILPIT, "/api/v1/search?query=#{URI.encode_www_form_component("to:#{EMAIL}")}")))
    message = list["messages"]&.first
    break if message

    sleep 1
  end
  check!(message, "no email for #{EMAIL}")
  body = JSON.parse(Net::HTTP.get(URI.join(MAILPIT, "/api/v1/message/#{message['ID']}")))
  link = body["HTML"][%r{http://[^"]+confirmation_token=[^"]+}]
  check!(link, "no confirmation link in email")
  URI(link.gsub("&amp;", "&")).request_uri
end

step("Email confirmed via link") do
  browser.get(confirmation_path)
  check!(browser.last.is_a?(Net::HTTPRedirection), "confirmation failed (#{browser.last.code})")
end

login = lambda do
  page = browser.get("/account/sign_in").body
  browser.post("/account/sign_in", form: {
    "authenticity_token" => browser.csrf(page), "customer[email]" => EMAIL, "customer[password]" => PASSWORD
  })
end

secret = step("First sign-in redirects to MFA enrollment") do
  login.call
  check!(browser.last["location"].to_s.end_with?("/account/mfa/new"), "redirected to #{browser.last['location']}")
  page = browser.get("/account/mfa/new").body
  check!(page.include?("<svg"), "QR code missing")
  page[%r{<code class="secret">([A-Z2-7 ]+)</code>}, 1].delete(" ")
end

step("Shop blocked until MFA is enabled") do
  browser.get("/")
  check!(browser.last["location"].to_s.end_with?("/account/mfa/new"), "shop reachable without MFA")
end

step("MFA enabled with a TOTP code, backup codes shown") do
  page = browser.get("/account/mfa/new").body
  browser.post("/account/mfa", form: { "authenticity_token" => browser.csrf(page), "otp_attempt" => ROTP::TOTP.new(secret).now })
  check!(browser.last.body.include?("Save your backup codes"), "enrollment failed (#{browser.last.code})")
end

step("Sign out, sign in again: password then TOTP code") do
  page = browser.get("/").body
  browser.post("/account/sign_out", form: { "_method" => "delete", "authenticity_token" => browser.csrf(page) })
  login.call
  check!(browser.last["location"].to_s.end_with?("/account/sign_in/otp"), "no OTP step: #{browser.last['location']}")
  page = browser.get("/account/sign_in/otp").body
  # Le code de l'enrôlement est consommé : attendre la période TOTP suivante (anti-rejeu)
  sleep 1 while ROTP::TOTP.new(secret).now == ROTP::TOTP.new(secret).at(Time.now - 30) || Time.now.to_i % 30 > 27
  code = ROTP::TOTP.new(secret).now
  browser.post("/account/sign_in/otp", form: { "authenticity_token" => browser.csrf(page), "otp_attempt" => code })
  if browser.last.code == "422" # même période que l'enrôlement : on attend la suivante
    sleep(30 - Time.now.to_i % 30 + 1)
    browser.post("/account/sign_in/otp", form: { "authenticity_token" => browser.csrf(page), "otp_attempt" => ROTP::TOTP.new(secret).now })
  end
  check!(browser.last["location"].to_s.end_with?("/"), "OTP step failed (#{browser.last.code})")
end

csrf = step("Catalog page renders the React bundle") do
  page = browser.get("/").body
  check!(page.include?('data-react-component="Catalog"'), "React mount point missing")
  check!(page =~ %r{<script src="/vite-dev/assets/application-[^"]+\.js"}, "Vite bundle tag missing")
  browser.get(page[%r{/vite-dev/assets/application-[^"]+\.js}])
  check!(browser.last.code == "200", "bundle not served (#{browser.last.code})")
  page[/name="csrf-token" content="([^"]+)"/, 1]
end

order = step("Order placed through the JSON API") do
  products = JSON.parse(browser.get("/api/products", "Accept" => "application/json").body)
  product = products.find { |p| p["stock_quantity"] >= 2 }
  browser.post("/api/orders", json: { items: [{ product_id: product["id"], quantity: 2 }] },
                              headers: { "X-CSRF-Token" => csrf, "Accept" => "application/json" })
  check!(browser.last.code == "201", "order failed (#{browser.last.code}): #{browser.last.body}")
  JSON.parse(browser.last.body)
end

puts "\nCustomer #{EMAIL} · order ##{order['id']} · total #{order['total']} € (#{order['items'].map { |i| "#{i['quantity']} × #{i['name']}" }.join(', ')})"
