class CreateServiceBookings < ActiveRecord::Migration[8.1]
  def change
    create_table :service_bookings do |t|
      t.references :user,
                   null: false,
                   foreign_key: true

      t.references :service_type,
                   null: false,
                   foreign_key: true

      t.references :service_area,
                   null: false,
                   foreign_key: true

      t.references :requested_slot,
                   null: false,
                   foreign_key: { to_table: :service_slots }

      t.references :service_slot,
                   null: true,
                   foreign_key: true

      t.references :address,
                   null: true,
                   foreign_key: true

      t.references :confirmed_by,
                   null: true,
                   foreign_key: { to_table: :users }

      t.string :booking_number, null: false
      t.jsonb :service_address, null: false

      t.string :vehicle_type
      t.string :vehicle_model

      t.text :battery_details
      t.text :customer_notes
      t.text :admin_notes

      t.decimal :estimated_price,
                precision: 12,
                scale: 2

      t.decimal :final_price,
                precision: 12,
                scale: 2

      t.string :payment_status,
               null: false,
               default: "pending"

      t.string :booking_status,
               null: false,
               default: "pending"

      t.datetime :confirmed_at
      t.datetime :completed_at

      t.text :rejection_reason
      t.text :reschedule_reason

      t.timestamps
    end

    add_index :service_bookings,
              :booking_number,
              unique: true

    add_index :service_bookings, :booking_status
    add_index :service_bookings, :payment_status

    add_check_constraint :service_bookings,
                         "estimated_price >= 0",
                         name: "service_bookings_estimated_price_check"

    add_check_constraint :service_bookings,
                         "final_price >= 0",
                         name: "service_bookings_final_price_check"
  end
end
