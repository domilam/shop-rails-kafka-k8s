# Pattern "transactional outbox" :
#   - outbox_events   : un événement métier est inséré DANS LA MÊME TRANSACTION que le changement
#                       qu'il décrit (commande créée, statut modifié). Debezium le lit dans le WAL et le
#                       publie sur Kafka. Pas de double écriture base + Kafka, donc ni perte ni événement fantôme.
#   - processed_events : côté consommateur, les identifiants d'événements déjà traités (idempotence :
#                       Kafka livre "au moins une fois", un même événement peut arriver deux fois).
class CreateOutboxAndProcessedEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :outbox_events, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.string   :aggregate_type, null: false   # "order" => topic shop.order.events
      t.string   :aggregate_id,   null: false   # id de la commande => clé Kafka (ordre garanti par commande)
      t.string   :event_type,     null: false   # OrderPlaced, OrderStatusChanged, OrderCancelled
      t.jsonb    :payload,        null: false   # état utile au consommateur (pas de relecture de la base)
      t.datetime :created_at,     null: false, default: -> { "CURRENT_TIMESTAMP" }
    end
    add_index :outbox_events, :created_at       # purge des anciens événements

    create_table :processed_events, primary_key: %i[consumer event_id] do |t|
      t.string   :consumer, null: false
      t.uuid     :event_id, null: false
      t.datetime :processed_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end

    reversible do |dir|
      # Publication dédiée, lue par le connecteur "pg-outbox" (slot séparé du connecteur de réplication).
      # Uniquement là où l'environnement CDC existe (sql/source-init.sql a créé dbz_publication).
      dir.up do
        if select_value("SELECT 1 FROM pg_publication WHERE pubname = 'dbz_publication'")
          execute "CREATE PUBLICATION dbz_outbox FOR TABLE outbox_events"
        end
      end
      dir.down { execute "DROP PUBLICATION IF EXISTS dbz_outbox" }
    end
  end
end
