module Admin
  class CustomersController < BaseController
    def index
      @customers = Customer.left_joins(:orders).group(:id)
                           .select("customers.*, COUNT(orders.id) AS orders_count").order(:id)
    end
  end
end
