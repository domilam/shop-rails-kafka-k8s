require "test_helper"

class OutboxTest < ActiveSupport::TestCase
  setup do
    @customer = create_customer
    @mug = create_product(name: "Mug", sku: "MUG-1", stock_quantity: 3, unit_price: "9.90", tax_rate: "20")
  end

  test "placing an order writes exactly one OrderPlaced event carrying the order state" do
    order = OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 2 }]).call

    events = OutboxEvent.where(aggregate_type: "order", aggregate_id: order.id.to_s)
    assert_equal ["OrderPlaced"], events.pluck(:event_type)

    payload = events.first.payload
    assert_equal order.id, payload["order_id"]
    assert_equal "pending", payload["status"]
    assert_equal @customer.email, payload.dig("customer", "email")
    assert_equal "23.76", payload["total"]
    assert_equal [{ "sku" => "MUG-1", "quantity" => 2, "line_total" => "23.76" }],
                 payload["items"].map { |item| item.slice("sku", "quantity", "line_total") }
  end

  test "a rejected order writes no event (same transaction as the order)" do
    assert_raises(OrderPlacement::Error) do
      OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 99 }]).call
    end
    assert_equal 0, OutboxEvent.count
  end

  test "status changes and cancellations are published with the previous status" do
    order = OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 1 }]).call

    order.change_status!("paid")
    order.change_status!("cancelled")

    events = OutboxEvent.where(aggregate_id: order.id.to_s).order(:created_at)
    assert_equal %w[OrderPlaced OrderStatusChanged OrderCancelled], events.pluck(:event_type)
    assert_equal %w[pending paid], events.drop(1).map { |event| event.payload["previous_status"] }
    assert_equal "cancelled", events.last.payload["status"]
  end

  test "events carry the current correlation id, or a new one outside a request" do
    Current.set(correlation_id: "req-42") do
      OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 1 }]).call
    end
    assert_equal "req-42", OutboxEvent.last.correlation_id

    Current.reset
    OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 1 }]).call
    assert_match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/, OutboxEvent.order(:created_at).last.correlation_id)
  end

  test "purge removes only old events" do
    OutboxEvent.create!(aggregate_type: "order", aggregate_id: "1", event_type: "OrderPlaced", payload: { order_id: 1 }, created_at: 8.days.ago)
    recent = OutboxEvent.create!(aggregate_type: "order", aggregate_id: "2", event_type: "OrderPlaced", payload: { order_id: 2 })

    assert_equal 1, OutboxEvent.purge_older_than(7.days)
    assert_equal [recent.id], OutboxEvent.pluck(:id)
  end
end
