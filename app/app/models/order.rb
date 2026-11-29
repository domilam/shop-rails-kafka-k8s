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
      cancelled!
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
      update!(status: new_status)
    end
  end
end
