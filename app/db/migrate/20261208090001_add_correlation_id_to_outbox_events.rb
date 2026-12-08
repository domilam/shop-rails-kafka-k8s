# Le correlation_id de l'opération d'origine voyage avec l'événement : Debezium le place dans
# l'en-tête Kafka "correlationId", et le consommateur le reprend dans ses logs et ses emails.
class AddCorrelationIdToOutboxEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :outbox_events, :correlation_id, :string
  end
end
