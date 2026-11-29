module Admin
  class OrdersController < BaseController
    def index
      @status = params[:status].presence_in(Order.statuses.keys)
      @orders = Order.includes(:customer).recent_first
      @orders = @orders.where(status: @status) if @status
    end

    def show
      @order = Order.includes(order_items: :product).find(params[:id])
    end

    def update
      @order = Order.find(params[:id])
      @order.change_status!(params.dig(:order, :status))
      redirect_to admin_order_path(@order), notice: "Order status updated."
    rescue ActiveRecord::RecordInvalid, ArgumentError => e
      redirect_to admin_order_path(@order), alert: e.message
    end
  end
end
