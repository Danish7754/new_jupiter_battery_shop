class CreateProducts < ActiveRecord::Migration[8.1]
  def change
    create_table :products do |t|
      t.references :category, null: false, foreign_key: true
      t.references :brand, null: false, foreign_key: true

      t.string :name, null: false
      t.string :slug, null: false
      t.string :sku, null: false
      t.string :model_number
      t.text :description

      t.decimal :capacity_ah, precision: 10, scale: 2, null: false
      t.decimal :voltage, precision: 6, scale: 2
      t.string :battery_type

      t.decimal :mrp, precision: 12, scale: 2, null: false
      t.decimal :selling_price, precision: 12, scale: 2, null: false

      t.decimal :exchange_discount,
                precision: 12,
                scale: 2,
                null: false,
                default: 0

      t.boolean :exchange_available, null: false, default: false

      t.integer :warranty_months
      t.text :warranty_details

      t.jsonb :specifications, null: false, default: {}

      t.boolean :is_active, null: false, default: true

      t.timestamps
    end

    add_index :products, :slug, unique: true
    add_index :products, :sku, unique: true
    add_index :products, :capacity_ah
    add_index :products, :selling_price

    add_check_constraint :products,
                         "mrp >= 0",
                         name: "products_mrp_check"

    add_check_constraint :products,
                         "selling_price >= 0",
                         name: "products_selling_price_check"

    add_check_constraint :products,
                         "exchange_discount >= 0",
                         name: "products_exchange_discount_check"

    add_check_constraint :products,
                         "mrp >= selling_price",
                         name: "products_price_comparison_check"

    add_check_constraint :products,
                         "exchange_discount <= selling_price",
                         name: "products_exchange_limit_check"

    add_check_constraint :products,
                         "capacity_ah > 0",
                         name: "products_capacity_check"
  end
end

