# Ajoute les nouvelles tables à la publication lue par Debezium (créée par sql/source-init.sql).
# Sans effet si la publication n'existe pas (base de test, autre environnement).
class AddShopTablesToCdcPublication < ActiveRecord::Migration[8.1]
  TABLES = %w[products order_items].freeze

  def up
    return unless publication_exists?
    execute "ALTER PUBLICATION dbz_publication ADD TABLE #{TABLES.join(', ')}"
  end

  def down
    return unless publication_exists?
    execute "ALTER PUBLICATION dbz_publication DROP TABLE #{TABLES.join(', ')}"
  end

  private

  def publication_exists?
    select_value("SELECT 1 FROM pg_publication WHERE pubname = 'dbz_publication'").present?
  end
end
