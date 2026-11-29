# Passe une commande : vérifie et réserve le stock, fige les prix, calcule les totaux.
# Tout se fait dans une transaction avec verrous sur les produits : deux commandes simultanées
# ne peuvent pas vendre le même stock.
class OrderPlacement
  MAX_LINES = 50
  MAX_QUANTITY = 1_000

  class Error < StandardError
    attr_reader :details

    def initialize(message, details = [])
      super(message)
      @details = details
    end
  end

  def initialize(customer, items)
    @customer = customer
    @items = items
  end

  def call
    quantities = normalized_quantities

    Order.transaction do
      # Verrouillage dans un ordre fixe (par id) pour éviter les interblocages
      products = Product.available.where(id: quantities.keys).order(:id).lock.index_by(&:id)
      check_availability!(quantities, products)

      order = @customer.orders.create!(status: :pending, amount: 0, subtotal: 0, tax_amount: 0)
      quantities.each do |product_id, quantity|
        product = products.fetch(product_id)
        line_subtotal = Money.round(product.unit_price * quantity)
        line_tax = Money.tax(line_subtotal, product.tax_rate)

        order.order_items.create!(
          product: product, quantity: quantity,
          unit_price: product.unit_price, tax_rate: product.tax_rate,
          line_subtotal: line_subtotal, line_tax: line_tax, line_total: line_subtotal + line_tax
        )
        product.update!(stock_quantity: product.stock_quantity - quantity)
      end

      items = order.order_items
      order.update!(
        subtotal: items.sum(&:line_subtotal),
        tax_amount: items.sum(&:line_tax),
        amount: items.sum(&:line_total)
      )
      # Même transaction que la commande : l'événement existe si et seulement si la commande existe
      order.publish_event!("OrderPlaced")
      order
    end
  end

  private

  # Regroupe les lignes d'un même produit et valide les quantités.
  def normalized_quantities
    raise Error, "Your cart is empty" if @items.blank?
    raise Error, "Too many lines in the order" if @items.size > MAX_LINES

    @items.each_with_object(Hash.new(0)) do |item, acc|
      product_id = Integer(item[:product_id], exception: false)
      quantity = Integer(item[:quantity], exception: false)
      raise Error, "Invalid order line" if product_id.nil? || quantity.nil? || quantity <= 0

      acc[product_id] += quantity
      raise Error, "Quantity too large" if acc[product_id] > MAX_QUANTITY
    end
  end

  def check_availability!(quantities, products)
    problems = quantities.filter_map do |product_id, quantity|
      product = products[product_id]
      if product.nil?
        { product_id: product_id, error: "unavailable" }
      elsif product.stock_quantity < quantity
        { product_id: product_id, name: product.name, error: "insufficient_stock",
          requested: quantity, available: product.stock_quantity }
      end
    end
    raise Error.new("Some products are not available in the requested quantity", problems) if problems.any?
  end
end
