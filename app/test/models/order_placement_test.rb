require "test_helper"

class OrderPlacementTest < ActiveSupport::TestCase
  setup do
    @customer = create_customer
    @coffee = create_product(name: "Coffee", stock_quantity: 5, unit_price: "18.90", tax_rate: "5.5")
    @mug = create_product(name: "Mug", stock_quantity: 3, unit_price: "9.99", tax_rate: "20")
  end

  test "creates the order, freezes prices, computes totals and decrements stock" do
    order = OrderPlacement.new(@customer, [
      { product_id: @coffee.id, quantity: 2 },
      { product_id: @mug.id, quantity: 3 }
    ]).call

    # Coffee : 2 × 18.90 = 37.80 HT, TVA 5.5 % = 2.079 -> 2.08
    # Mug    : 3 × 9.99  = 29.97 HT, TVA 20 %  = 5.994 -> 5.99
    assert order.pending?
    assert_equal BigDecimal("67.77"), order.subtotal
    assert_equal BigDecimal("8.07"), order.tax_amount
    assert_equal BigDecimal("75.84"), order.amount
    assert_equal 2, order.order_items.count

    coffee_line = order.order_items.find_by!(product: @coffee)
    assert_equal BigDecimal("18.90"), coffee_line.unit_price
    assert_equal BigDecimal("5.5"), coffee_line.tax_rate
    assert_equal BigDecimal("39.88"), coffee_line.line_total

    assert_equal 3, @coffee.reload.stock_quantity
    assert_equal 0, @mug.reload.stock_quantity
  end

  test "merges duplicate lines for the same product" do
    order = OrderPlacement.new(@customer, [
      { product_id: @coffee.id, quantity: 1 }, { product_id: @coffee.id, quantity: 2 }
    ]).call

    assert_equal 1, order.order_items.count
    assert_equal 3, order.order_items.first.quantity
    assert_equal 2, @coffee.reload.stock_quantity
  end

  test "rejects the whole order when stock is insufficient, without changing anything" do
    error = assert_raises(OrderPlacement::Error) do
      OrderPlacement.new(@customer, [
        { product_id: @coffee.id, quantity: 1 }, { product_id: @mug.id, quantity: 4 }
      ]).call
    end

    assert_equal [{ product_id: @mug.id, name: "Mug", error: "insufficient_stock", requested: 4, available: 3 }], error.details
    assert_equal 0, Order.count
    assert_equal 5, @coffee.reload.stock_quantity
    assert_equal 3, @mug.reload.stock_quantity
  end

  test "rejects inactive products, empty carts and invalid quantities" do
    @coffee.update!(active: false)
    assert_raises(OrderPlacement::Error) { OrderPlacement.new(@customer, [{ product_id: @coffee.id, quantity: 1 }]).call }
    assert_raises(OrderPlacement::Error) { OrderPlacement.new(@customer, []).call }
    assert_raises(OrderPlacement::Error) { OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 0 }]).call }
    assert_raises(OrderPlacement::Error) { OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: "abc" }]).call }
  end

  test "cancelling an order returns the stock" do
    order = OrderPlacement.new(@customer, [{ product_id: @mug.id, quantity: 2 }]).call
    assert_equal 1, @mug.reload.stock_quantity

    order.change_status!("cancelled")

    assert order.reload.cancelled?
    assert_equal 3, @mug.reload.stock_quantity
    assert_raises(ActiveRecord::RecordInvalid) { order.change_status!("paid") }
  end
end
