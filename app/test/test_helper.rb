ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: 1)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def create_customer(email: "jane@example.com", password: "correct-horse-battery", confirmed: true, mfa_secret: nil, **attrs)
      customer = Customer.new(first_name: "Jane", last_name: "Doe", email: email,
                              password: password, password_confirmation: password, **attrs)
      customer.skip_confirmation! if confirmed
      customer.save!
      customer.enable_mfa!(mfa_secret) if mfa_secret
      customer
    end

    def create_product(**attrs)
      Product.create!({ sku: "SKU-#{SecureRandom.hex(3)}", name: "Product", stock_quantity: 10,
                        unit_price: "10.00", tax_rate: "20" }.merge(attrs))
    end
  end
end
