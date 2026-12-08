require "test_helper"

# Le consommateur doit supporter la livraison "au moins une fois" de Kafka.
class OrderEventHandlerTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  # Simule un serveur SMTP en panne
  class FailingDelivery
    def initialize(*) = nil
    def deliver!(*) = raise(Net::SMTPServerBusy, "SMTP unavailable")
  end
  ActionMailer::Base.add_delivery_method :failing, FailingDelivery

  setup do
    customer = create_customer
    product = create_product(stock_quantity: 5, unit_price: "10.00", tax_rate: "20")
    order = OrderPlacement.new(customer, [{ product_id: product.id, quantity: 1 }]).call
    @event = OutboxEvent.find_by!(aggregate_id: order.id.to_s, event_type: "OrderPlaced")
  end

  test "an event delivered twice sends a single email" do
    assert_emails 1 do
      assert_equal :processed, handle(@event)
      assert_equal :duplicate, handle(@event)
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal ["jane@example.com"], mail.to
    assert_match "is confirmed", mail.subject
    assert_match "12.00", mail.body.encoded
  end

  test "if sending fails, the event is not marked as processed and is retried" do
    OrderMailer.delivery_method = :failing
    assert_raises(Net::SMTPServerBusy) { handle(@event) }
    assert_equal 0, ProcessedEvent.count, "the claim must be rolled back with the failed processing"

    OrderMailer.delivery_method = :test
    assert_emails(1) { assert_equal :processed, handle(@event) }
  ensure
    OrderMailer.delivery_method = :test
  end

  test "the e-mail carries the correlation id of the order" do
    Current.set(correlation_id: "checkout-abc-123") { handle(@event) }

    assert_equal "checkout-abc-123", ActionMailer::Base.deliveries.last.header["X-Correlation-Id"].value
  ensure
    Current.reset
  end

  test "unknown event types are ignored" do
    assert_no_emails { assert_equal :ignored, OrderEventHandler.call(event_id: SecureRandom.uuid, event_type: "Other", payload: {}) }
  end

  private

  # Ce que reçoit le consommateur : id et type en en-têtes Kafka, payload en JSON
  def handle(event)
    OrderEventHandler.call(event_id: event.id, event_type: event.event_type, payload: JSON.parse(event.payload.to_json))
  end
end
