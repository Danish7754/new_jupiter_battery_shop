class CreatePayments < ActiveRecord::Migration[8.1]
  def change
    create_table :payments do |t|
      t.references :order,
                   null: true,
                   foreign_key: true

      t.references :service_booking,
                   null: true,
                   foreign_key: true

      t.string :payment_method, null: false
      t.string :payment_gateway
      t.string :gateway_order_id
      t.string :transaction_id

      t.decimal :amount,
                precision: 12,
                scale: 2,
                null: false

      t.decimal :refunded_amount,
                precision: 12,
                scale: 2,
                null: false,
                default: 0

      t.string :status,
               null: false,
               default: "pending"

      t.datetime :paid_at

      t.timestamps
    end

    add_index :payments, :gateway_order_id
    add_index :payments, :transaction_id
    add_index :payments, :status

    add_check_constraint :payments,
                         "num_nonnulls(order_id, service_booking_id) = 1",
                         name: "payments_exactly_one_parent_check"

    add_check_constraint :payments,
                         "amount >= 0",
                         name: "payments_amount_check"

    add_check_constraint :payments,
                         "refunded_amount >= 0",
                         name: "payments_refunded_amount_check"

    add_check_constraint :payments,
                         "refunded_amount <= amount",
                         name: "payments_refund_limit_check"
  end
end
