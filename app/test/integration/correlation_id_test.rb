require "test_helper"

# Le correlation_id suit une commande : requête HTTP → événement outbox → (Kafka) → email.
class CorrelationIdTest < ActionDispatch::IntegrationTest
  PASSWORD = "correct-horse-battery".freeze

  setup do
    Customers::SessionsController::RATE_LIMIT_STORE.clear
    @secret = Customer.generate_otp_secret
    @customer = create_customer(password: PASSWORD, mfa_secret: @secret)
    @product = create_product(stock_quantity: 5, unit_price: "10.00", tax_rate: "20")
  end

  test "the request id of the API call becomes the correlation id of the order event" do
    sign_in_fully

    post api_orders_path, params: { items: [{ product_id: @product.id, quantity: 1 }] },
                          headers: { "X-Request-Id" => "checkout-abc-123" }, as: :json

    assert_response :created
    assert_equal "checkout-abc-123", response.headers["X-Request-Id"], "the id is returned to the client"
    event = OutboxEvent.find_by!(aggregate_id: response.parsed_body["id"].to_s, event_type: "OrderPlaced")
    assert_equal "checkout-abc-123", event.correlation_id
  end

  test "without an incoming id, Rails generates one and it is still propagated" do
    sign_in_fully

    post api_orders_path, params: { items: [{ product_id: @product.id, quantity: 1 }] }, as: :json

    generated = response.headers["X-Request-Id"]
    assert generated.present?
    assert_equal generated, OutboxEvent.order(:created_at).last.correlation_id
  end

  private

  def sign_in_fully
    post customer_session_path, params: { customer: { email: @customer.email, password: PASSWORD } }
    post customer_otp_path, params: { otp_attempt: ROTP::TOTP.new(@secret).now }
    assert_redirected_to root_path
  end
end
