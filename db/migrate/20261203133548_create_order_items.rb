class CreateOrderItems < ActiveRecord::Migration[8.1]
  def change
    create_table :order_items do |t|
      t.references :order, null: false, foreign_key: true
      t.references :product, null: false, foreign_key: true

      t.string :product_name, null: false
      t.string :sku, null: false

      t.integer :warranty_months, null: false, default: 0
      t.text :warranty_details

      t.integer :quantity, null: false
      t.integer :exchange_quantity, null: false, default: 0

      t.decimal :unit_price,
                precision: 12,
                scale: 2,
                null: false

      t.decimal :unit_exchange_discount,
                precision: 12,
                scale: 2,
                null: false,
                default: 0

      t.decimal :total_price,
                precision: 12,
                scale: 2,
                null: false

      t.timestamps
    end

    add_check_constraint :order_items,
                         "quantity > 0",
                         name: "order_items_quantity_check"

    add_check_constraint :order_items,
                         "exchange_quantity >= 0",
                         name: "order_items_exchange_quantity_check"

    add_check_constraint :order_items,
                         "exchange_quantity <= quantity",
                         name: "order_items_exchange_quantity_limit_check"

    add_check_constraint :order_items,
                         "warranty_months >= 0",
                         name: "order_items_warranty_months_check"

    add_check_constraint :order_items,
                         "unit_price >= 0",
                         name: "order_items_unit_price_check"

    add_check_constraint :order_items,
                         "unit_exchange_discount >= 0",
                         name: "order_items_unit_exchange_discount_check"

    add_check_constraint :order_items,
                         "total_price >= 0",
                         name: "order_items_total_price_check"
  end
end
