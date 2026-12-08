class CreateOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :orders do |t|
      t.references :user, null: false, foreign_key: true

      t.references :address, null: true, foreign_key: true

      t.references :service_area, null: true, foreign_key: true

      t.string :order_number, null: false
      t.string :fulfillment_type, null: false
      t.jsonb :delivery_address

      t.decimal :subtotal, precision: 12, scale: 2, null: false

      t.decimal :exchange_discount, precision: 12, scale: 2, null: false, default: 0

      t.decimal :delivery_charge, precision: 12, scale: 2, null: false, default: 0

      t.decimal :total_amount, precision: 12, scale: 2, null: false

      t.string :payment_method, null: false
      t.string :payment_status, null: false, default: "pending"
      t.string :order_status, null: false, default: "pending"

      t.text :customer_notes

      t.datetime :reservation_expires_at
      t.datetime :placed_at
      t.datetime :delivered_at
      t.datetime :picked_up_at

      t.timestamps
    end

    add_index :orders, :order_number, unique: true

    add_check_constraint :orders,
                         "subtotal >= 0",
                         name: "orders_subtotal_check"

    add_check_constraint :orders,
                         "exchange_discount >= 0",
                         name: "orders_exchange_discount_check"

    add_check_constraint :orders,
                         "delivery_charge >= 0",
                         name: "orders_delivery_charge_check"

    add_check_constraint :orders,
                         "total_amount >= 0",
                         name: "orders_total_amount_check"
  end
end
