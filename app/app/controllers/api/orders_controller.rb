module Api
  class OrdersController < BaseController
    def index
      orders = current_customer.orders.recent_first.includes(order_items: :product)
      render json: orders.map { |order| order_json(order) }
    end

    def show
      render json: order_json(current_customer.orders.includes(order_items: :product).find(params[:id]))
    end

    # Body : { "items": [ { "product_id": 1, "quantity": 2 }, ... ] }
    def create
      items = params.permit(items: %i[product_id quantity]).fetch(:items, [])
      order = OrderPlacement.new(current_customer, items).call
      render json: order_json(order), status: :created
    rescue OrderPlacement::Error => e
      render json: { error: e.message, details: e.details }, status: :unprocessable_content
    end

    private

    def order_json(order)
      {
        id: order.id,
        status: order.status,
        created_at: order.created_at.iso8601,
        subtotal: money(order.subtotal),
        tax_amount: money(order.tax_amount),
        total: money(order.amount),
        items: order.order_items.map { |item|
          {
            product_id: item.product_id,
            name: item.product.name,
            sku: item.product.sku,
            quantity: item.quantity,
            unit_price: money(item.unit_price),
            tax_rate: item.tax_rate.to_s("F"),
            line_subtotal: money(item.line_subtotal),
            line_tax: money(item.line_tax),
            line_total: money(item.line_total)
          }
        }
      }
    end
  end
end
