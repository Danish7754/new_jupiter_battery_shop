class CreateCartItems < ActiveRecord::Migration[8.1]
  def change
    create_table :cart_items do |t|
      t.references :cart, null: false, foreign_key: true, index: false

      t.references :product, null: false, foreign_key: true

      t.integer :quantity, null: false, default: 1
      t.integer :exchange_quantity, null: false, default: 0

      t.timestamps
    end

    add_index :cart_items,
              [:cart_id, :product_id],
              unique: true

    add_check_constraint :cart_items,"quantity > 0",name: "cart_items_quantity_check"

    add_check_constraint :cart_items, "exchange_quantity >= 0", name: "cart_items_exchange_quantity_check"

    add_check_constraint :cart_items,"exchange_quantity <= quantity",name: "cart_items_exchange_quantity_limit_check"
  end
end
