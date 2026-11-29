# Événements Kafka déjà traités, par consommateur (clé primaire : consumer + event_id).
class ProcessedEvent < ApplicationRecord
  self.primary_key = %i[consumer event_id]

  # true si l'événement est nouveau pour ce consommateur (et le marque comme traité),
  # false s'il a déjà été traité. À appeler dans la transaction du traitement : en cas
  # d'échec, la marque est annulée et l'événement sera retraité à la livraison suivante.
  def self.claim(consumer:, event_id:)
    result = insert({ consumer: consumer, event_id: event_id }, unique_by: %i[consumer event_id], returning: [:event_id])
    result.rows.any?
  end
end
