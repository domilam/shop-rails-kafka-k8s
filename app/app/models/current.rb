# Contexte de la requête HTTP ou du message Kafka en cours de traitement, remis à zéro à chaque fois.
#   correlation_id : identifiant qui suit une opération de bout en bout
#     requête HTTP (X-Request-Id) → événement outbox → en-tête Kafka → consommateur → email
#   Il apparaît dans chaque ligne de log JSON : un filtre dans Datadog montre tout le parcours.
class Current < ActiveSupport::CurrentAttributes
  attribute :correlation_id
end
