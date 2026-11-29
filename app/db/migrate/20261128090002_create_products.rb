class CreateProducts < ActiveRecord::Migration[8.1]
  def change
    create_table :products do |t|
      t.string  :sku,            null: false
      t.string  :name,           null: false
      t.text    :description
      t.integer :stock_quantity, null: false, default: 0
      t.decimal :unit_price,     null: false, precision: 10, scale: 2   # prix unitaire HT
      t.decimal :tax_rate,       null: false, precision: 5,  scale: 2, default: 20  # TVA en %
      t.boolean :active,         null: false, default: true
      t.timestamps
    end
    add_index :products, :sku, unique: true

    add_check_constraint :products, "stock_quantity >= 0",            name: "products_stock_non_negative"
    add_check_constraint :products, "unit_price >= 0",                name: "products_price_non_negative"
    add_check_constraint :products, "tax_rate >= 0 AND tax_rate <= 100", name: "products_tax_rate_range"
  end
end
