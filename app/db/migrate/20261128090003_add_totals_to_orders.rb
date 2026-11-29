# La table "orders" existe déjà : "amount" reste le total TTC, on ajoute le détail HT / TVA.
class AddTotalsToOrders < ActiveRecord::Migration[8.1]
  def change
    change_table :orders, bulk: true do |t|
      t.decimal  :subtotal,   precision: 10, scale: 2   # total HT
      t.decimal  :tax_amount, precision: 10, scale: 2   # total TVA
      t.datetime :updated_at
    end
    add_index :orders, :customer_id

    reversible do |dir|
      dir.up do
        execute "UPDATE orders SET updated_at = created_at"
        change_column_null :orders, :updated_at, false
      end
    end
  end
end
