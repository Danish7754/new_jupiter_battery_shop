class CreateServiceSlots < ActiveRecord::Migration[8.1]
  def change
    create_table :service_slots do |t|
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false

      t.integer :max_bookings, null: false
      t.boolean :is_active, null: false, default: true

      t.timestamps
    end

    add_index :service_slots,
              [ :starts_at, :ends_at ],
              unique: true

    add_index :service_slots, :starts_at

    add_check_constraint :service_slots,
                         "ends_at > starts_at",
                         name: "service_slots_time_range_check"

    add_check_constraint :service_slots,
                         "max_bookings > 0",
                         name: "service_slots_max_bookings_check"
  end
end
