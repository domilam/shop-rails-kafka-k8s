class CreateOrderItems < ActiveRecord::Migration[8.1]
  def change
    create_table :order_items do |t|
      # orders.id et products.id : orders vient de source-init.sql (SERIAL => integer)
      t.references :order,   null: false, type: :integer, foreign_key: true
      t.references :product, null: false, foreign_key: true
      t.integer :quantity,   null: false
      # Prix et taux figés au moment de la commande (le produit peut changer ensuite)
      t.decimal :unit_price,    null: false, precision: 10, scale: 2
      t.decimal :tax_rate,      null: false, precision: 5,  scale: 2
      t.decimal :line_subtotal, null: false, precision: 10, scale: 2
      t.decimal :line_tax,      null: false, precision: 10, scale: 2
      t.decimal :line_total,    null: false, precision: 10, scale: 2
      t.timestamps
    end
    add_check_constraint :order_items, "quantity > 0", name: "order_items_quantity_positive"
  end
end
