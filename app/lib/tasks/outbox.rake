namespace :outbox do
  # Les événements sont publiés par Debezium depuis le WAL dès le commit : les lignes de la table
  # ne servent plus ensuite qu'au diagnostic. À planifier (cron, CronJob Kubernetes...).
  desc "Delete outbox events older than DAYS (default 7)"
  task purge: :environment do
    days = Integer(ENV.fetch("DAYS", "7"))
    deleted = OutboxEvent.purge_older_than(days.days)
    puts "Deleted #{deleted} outbox event(s) older than #{days} days"
  end
end
