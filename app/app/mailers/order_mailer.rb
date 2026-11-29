# Emails envoyés par le consommateur d'événements (order-notifier), à partir du payload de l'événement.
class OrderMailer < ApplicationMailer
  default from: "Shop <orders@shop.local>"

  def confirmation(payload)
    @order = payload.deep_symbolize_keys
    mail to: @order.dig(:customer, :email), subject: "Your order ##{@order[:order_id]} is confirmed"
  end

  def status_update(payload)
    @order = payload.deep_symbolize_keys
    mail to: @order.dig(:customer, :email), subject: "Order ##{@order[:order_id]}: #{@order[:status].to_s.humanize}"
  end
end
