# Événement métier à publier sur Kafka (via Debezium, connecteur pg-outbox).
# Toujours créé à l'intérieur de la transaction du changement qu'il décrit : s'il y a rollback,
# l'événement disparaît avec le reste ; s'il y a commit, il sera publié même si l'app plante juste après.
class OutboxEvent < ApplicationRecord
  RETENTION = 7.days

  validates :aggregate_type, :aggregate_id, :event_type, :payload, presence: true

  def self.publish!(aggregate_type:, aggregate_id:, event_type:, payload:)
    unless connection.transaction_open?
      raise ArgumentError, "OutboxEvent.publish! must run inside the business transaction"
    end

    create!(aggregate_type: aggregate_type, aggregate_id: aggregate_id.to_s, event_type: event_type, payload: payload,
            # Hors requête HTTP (console, tâche planifiée) : un nouvel identifiant
            correlation_id: Current.correlation_id.presence || SecureRandom.uuid)
  end

  # Les lignes ne servent qu'à être lues dans le WAL par Debezium : on peut purger les anciennes.
  def self.purge_older_than(age = RETENTION)
    where(created_at: ...age.ago).delete_all
  end
end
