# customers et orders sont aussi alimentées hors de Rails (psql, DBeaver, scripts/test-replication.ps1) :
# un défaut côté base évite que ces INSERT échouent sur updated_at NOT NULL.
class DefaultUpdatedAtForLegacyWriters < ActiveRecord::Migration[8.1]
  def change
    change_column_default :customers, :updated_at, from: nil, to: -> { "CURRENT_TIMESTAMP" }
    change_column_default :orders, :updated_at, from: nil, to: -> { "CURRENT_TIMESTAMP" }
  end
end
