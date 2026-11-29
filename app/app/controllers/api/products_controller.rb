module Api
  class ProductsController < BaseController
    def index
      products = Product.available.by_name
      render json: products.map { |product|
        {
          id: product.id,
          sku: product.sku,
          name: product.name,
          description: product.description,
          stock_quantity: product.stock_quantity,
          unit_price: money(product.unit_price),
          tax_rate: product.tax_rate.to_s("F"),
          price_incl_tax: money(product.price_incl_tax)
        }
      }
    end
  end
end
