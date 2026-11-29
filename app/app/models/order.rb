# Table "orders" existante : amount = total TTC, subtotal = total HT, tax_amount = TVA.
class Order < ApplicationRecord
  # Valeurs historiques en majuscules (données de source-init.sql)
  STATUSES = {
    pending:   "NEW",
    paid:      "PAID",
    shipped:   "SHIPPED",
    cancelled: "CANCELLED"
  }.freeze

  enum :status, STATUSES, validate: true

  belongs_to :customer
  has_many :order_items, dependent: :destroy
  has_many :products, through: :order_items

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def self.status_options
    STATUSES.keys.map { |key| [key.to_s.humanize, key] }
  end

  def cancellable?
    pending? || paid?
  end

  # Annulation : le stock réservé est rendu aux produits.
  def cancel!
    transaction do
      lock!
      raise ActiveRecord::RecordInvalid.new(self), "Order cannot be cancelled" unless cancellable?

      order_items.includes(:product).each do |item|
        item.product.lock!
        item.product.increment!(:stock_quantity, item.quantity)
      end
      previous_status = status
      cancelled!
      publish_event!("OrderCancelled", previous_status: previous_status)
    end
  end

  # Changement de statut depuis l'admin : l'annulation passe par cancel! pour restaurer le stock.
  def change_status!(new_status)
    new_status = new_status.to_s
    return if new_status == status
    raise ArgumentError, "Unknown status" unless STATUSES.key?(new_status.to_sym)

    if new_status == "cancelled"
      cancel!
    elsif cancelled?
      raise ActiveRecord::RecordInvalid.new(self), "A cancelled order cannot be reopened"
    else
      transaction do
        previous_status = status
        update!(status: new_status)
        publish_event!("OrderStatusChanged", previous_status: previous_status)
      end
    end
  end

  # Événement métier dans l'outbox (à appeler dans la transaction du changement).
  # Le payload porte l'état utile aux consommateurs ("event-carried state") : ils n'ont pas
  # besoin d'interroger cette base, et l'événement reste vrai même si la commande change ensuite.
  def publish_event!(event_type, **extra)
    OutboxEvent.publish!(aggregate_type: "order", aggregate_id: id, event_type: event_type,
                         payload: event_payload.merge(extra))
  end

  def event_payload
    {
      order_id: id,
      status: status,
      customer: { id: customer.id, email: customer.email, first_name: customer.first_name },
      subtotal: format("%.2f", subtotal.to_d),
      tax_amount: format("%.2f", tax_amount.to_d),
      total: format("%.2f", amount.to_d),
      currency: "EUR",
      items: order_items.includes(:product).map { |item|
        { product_id: item.product_id, sku: item.product.sku, name: item.product.name,
          quantity: item.quantity, unit_price: format("%.2f", item.unit_price), tax_rate: item.tax_rate.to_s("F"),
          line_total: format("%.2f", item.line_total) }
      },
      occurred_at: Time.current.iso8601
    }
  end
end
