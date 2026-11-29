# Traite un événement du topic shop.order.events (envoyé par le consommateur bin/order-notifier).
#
# Idempotence : Kafka livre "au moins une fois" (redémarrage, rééquilibrage, offset non commité...).
# L'identifiant de l'événement est réservé dans processed_events dans la même transaction que le
# traitement : un doublon est ignoré, et un échec annule la réservation pour un nouvel essai.
# Limite assumée : l'email lui-même n'est pas transactionnel ; un crash entre l'envoi et le commit
# peut produire un second email (au-moins-une-fois). Jamais zéro, rarement deux.
class OrderEventHandler
  CONSUMER = "order-notifier".freeze
  HANDLED = %w[OrderPlaced OrderStatusChanged OrderCancelled].freeze

  # Renvoie :processed, :duplicate ou :ignored
  def self.call(event_id:, event_type:, payload:)
    return :ignored unless HANDLED.include?(event_type)

    # requires_new : vraie transaction (ou savepoint) propre à ce traitement, annulée en cas d'échec
    ProcessedEvent.transaction(requires_new: true) do
      next :duplicate unless ProcessedEvent.claim(consumer: CONSUMER, event_id: event_id)

      mail = event_type == "OrderPlaced" ? OrderMailer.confirmation(payload) : OrderMailer.status_update(payload)
      mail.deliver_now
      :processed
    end
  end
end
