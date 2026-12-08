class CreateBatteryExchanges < ActiveRecord::Migration[8.1]
  def change
    create_table :battery_exchanges do |t|
      t.references :order_item,
                   null: false,
                   foreign_key: true

      t.string :old_battery_brand
      t.string :old_battery_type

      t.decimal :old_battery_capacity_ah,
                precision: 8,
                scale: 2

      t.string :old_battery_condition

      t.decimal :exchange_value,
                precision: 12,
                scale: 2,
                null: false

      t.string :status,
               null: false,
               default: "pending"

      t.datetime :collected_at
      t.text :notes

      t.timestamps
    end

    add_index :battery_exchanges, :status

    add_check_constraint :battery_exchanges,
                         "old_battery_capacity_ah > 0",
                         name: "battery_exchanges_capacity_check"

    add_check_constraint :battery_exchanges,
                         "exchange_value >= 0",
                         name: "battery_exchanges_value_check"
  end
end
