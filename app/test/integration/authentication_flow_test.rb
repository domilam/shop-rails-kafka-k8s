require "test_helper"

class AuthenticationFlowTest < ActionDispatch::IntegrationTest
  PASSWORD = "correct-horse-battery".freeze

  # Les limiteurs sont en mémoire et partagés entre les tests (même IP) : on les remet à zéro
  setup do
    Customers::SessionsController::RATE_LIMIT_STORE.clear
    MfaController::RATE_LIMIT_STORE.clear
  end

  test "sign-in attempts are rate limited per IP" do
    10.times { sign_in_with_password("nobody@example.com", PASSWORD) }
    assert_response :unprocessable_content

    sign_in_with_password("nobody@example.com", PASSWORD)
    assert_redirected_to new_customer_session_path
    assert_equal "Too many attempts. Please wait a few minutes.", flash[:alert]
  end

  test "sign up sends a confirmation email and the account cannot sign in before confirmation" do
    assert_emails 1 do
      post customer_registration_path, params: { customer: {
        first_name: "Jane", last_name: "Doe", email: "jane@example.com",
        password: PASSWORD, password_confirmation: PASSWORD
      } }
    end
    customer = Customer.find_by!(email: "jane@example.com")
    assert_not customer.confirmed?

    mail = ActionMailer::Base.deliveries.last
    assert_equal ["jane@example.com"], mail.to
    link = mail.body.encoded[%r{http://[^"]+confirmation_token=[^"]+}]
    assert link, "confirmation link expected in the email"

    sign_in_with_password("jane@example.com", PASSWORD)
    assert_redirected_to new_customer_session_path
    follow_redirect!
    assert_match "confirm your email", response.body

    get URI(link).request_uri
    assert customer.reload.confirmed?
  end

  test "first sign-in forces MFA enrollment, then shows backup codes" do
    customer = create_customer(password: PASSWORD)

    sign_in_with_password(customer.email, PASSWORD)
    assert_redirected_to new_mfa_path

    get root_path
    assert_redirected_to new_mfa_path, "the shop must not be reachable before MFA is set up"
    get api_products_path, as: :json
    assert_response :forbidden

    get new_mfa_path
    assert_response :success
    secret = session[:pending_otp_secret]
    assert secret.present?

    post mfa_path, params: { otp_attempt: "000000" }
    assert_response :unprocessable_content

    post mfa_path, params: { otp_attempt: ROTP::TOTP.new(secret).now }
    assert_response :success
    assert_match "Save your backup codes", response.body
    assert customer.reload.mfa_enabled?
    assert_equal 10, customer.otp_backup_codes.size
    assert_not_equal secret, customer.read_attribute_before_type_cast(:otp_secret), "otp_secret must be encrypted at rest"

    get root_path
    assert_response :success
  end

  test "sign-in with MFA requires a valid TOTP code before opening the session" do
    secret = Customer.generate_otp_secret
    customer = create_customer(password: PASSWORD, mfa_secret: secret)

    sign_in_with_password(customer.email, PASSWORD)
    assert_redirected_to customer_otp_path

    get root_path
    assert_redirected_to new_customer_session_path, "password alone must not open a session"

    post customer_otp_path, params: { otp_attempt: "123456" }
    assert_response :unprocessable_content

    post customer_otp_path, params: { otp_attempt: ROTP::TOTP.new(secret).now }
    assert_redirected_to root_path
    get root_path
    assert_response :success
  end

  test "a TOTP code cannot be replayed" do
    secret = Customer.generate_otp_secret
    customer = create_customer(password: PASSWORD, mfa_secret: secret)
    code = ROTP::TOTP.new(secret).now

    sign_in_with_password(customer.email, PASSWORD)
    post customer_otp_path, params: { otp_attempt: code }
    assert_redirected_to root_path
    delete destroy_customer_session_path

    sign_in_with_password(customer.email, PASSWORD)
    post customer_otp_path, params: { otp_attempt: code }
    assert_response :unprocessable_content
  end

  test "a backup code works exactly once" do
    customer = create_customer(password: PASSWORD)
    customer.enable_mfa!(Customer.generate_otp_secret)
    backup_code = customer.regenerate_backup_codes!.first

    sign_in_with_password(customer.email, PASSWORD)
    post customer_otp_path, params: { otp_attempt: backup_code }
    assert_redirected_to root_path
    delete destroy_customer_session_path

    sign_in_with_password(customer.email, PASSWORD)
    post customer_otp_path, params: { otp_attempt: backup_code }
    assert_response :unprocessable_content
    assert_equal 9, customer.reload.otp_backup_codes.size
  end

  test "wrong passwords give a generic message and lock the account after 5 attempts" do
    customer = create_customer(password: PASSWORD)

    sign_in_with_password("nobody@example.com", PASSWORD)
    assert_response :unprocessable_content
    unknown_message = flash[:alert]

    5.times { sign_in_with_password(customer.email, "wrong-password-123") }
    assert_equal unknown_message, flash[:alert], "same message for unknown email and wrong password"
    assert customer.reload.access_locked?

    sign_in_with_password(customer.email, PASSWORD)
    assert_response :unprocessable_content, "a locked account cannot sign in, even with the right password"
  end

  test "wrong MFA codes also lock the account" do
    customer = create_customer(password: PASSWORD, mfa_secret: Customer.generate_otp_secret)
    sign_in_with_password(customer.email, PASSWORD)

    5.times { post customer_otp_path, params: { otp_attempt: "000000" } }
    assert customer.reload.access_locked?
    assert_redirected_to new_customer_session_path
  end

  test "password reset does not sign the customer in (MFA cannot be bypassed)" do
    customer = create_customer(password: PASSWORD, mfa_secret: Customer.generate_otp_secret)
    token = customer.send_reset_password_instructions

    put customer_password_path, params: { customer: {
      reset_password_token: token, password: "another-long-password", password_confirmation: "another-long-password"
    } }
    get root_path
    assert_redirected_to new_customer_session_path
  end

  test "the admin area is restricted to admins" do
    secret = Customer.generate_otp_secret
    customer = create_customer(password: PASSWORD, mfa_secret: secret)
    sign_in_fully(customer, secret)

    get admin_products_path
    assert_redirected_to root_path

    customer.update!(admin: true)
    get admin_products_path
    assert_response :success
  end

  test "orders API places an order for the signed-in customer" do
    secret = Customer.generate_otp_secret
    customer = create_customer(password: PASSWORD, mfa_secret: secret)
    product = create_product(stock_quantity: 2, unit_price: "12.50", tax_rate: "20")
    sign_in_fully(customer, secret)

    post api_orders_path, params: { items: [{ product_id: product.id, quantity: 3 }] }, as: :json
    assert_response :unprocessable_content
    assert_equal "insufficient_stock", response.parsed_body["details"].first["error"]

    post api_orders_path, params: { items: [{ product_id: product.id, quantity: 2 }] }, as: :json
    assert_response :created
    assert_equal "30.00", response.parsed_body["total"]
    assert_equal 0, product.reload.stock_quantity

    get api_orders_path, as: :json
    assert_equal 1, response.parsed_body.size
  end

  test "API requires authentication" do
    get api_orders_path, as: :json
    assert_response :unauthorized
  end

  private

  def sign_in_with_password(email, password)
    post customer_session_path, params: { customer: { email: email, password: password } }
  end

  def sign_in_fully(customer, secret)
    sign_in_with_password(customer.email, PASSWORD)
    post customer_otp_path, params: { otp_attempt: ROTP::TOTP.new(secret).now }
    assert_redirected_to root_path
  end
end
