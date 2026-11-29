# db:migrate "sûr" pour cette application.
#
# Depuis Rails 7.1, db:migrate appelle initialize_database : sur une base sans table schema_migrations,
# il charge d'abord db/schema.rb, dont les create_table ... force: :cascade SUPPRIMENT les tables
# customers / orders créées par sql/source-init.sql (données perdues, tables retirées de la
# publication Debezium). C'est le cas de toute base neuve : Compose après "down -v", Kubernetes...
#
# Ici la base n'est jamais vide (source-init.sql crée les tables d'origine) : on exécute donc
# toujours les migrations, sans jamais charger le schéma. schema.rb reste généré pour les tests.
Rake::Task["db:migrate"].clear_actions

namespace :db do
  task :migrate do
    ActiveRecord::Tasks::DatabaseTasks.migrate(skip_initialize: true)
    Rake::Task["db:_dump"].invoke
  end
end
