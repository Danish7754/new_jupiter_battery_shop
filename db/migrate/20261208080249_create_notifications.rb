class CreateNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :user,
                   null: false,
                   foreign_key: true

      t.references :order,
                   null: true,
                   foreign_key: true

      t.references :service_booking,
                   null: true,
                   foreign_key: true

      t.string :title, null: false
      t.text :message, null: false

      t.string :channel, null: false

      t.string :status,
               null: false,
               default: "pending"

      t.string :provider_message_id

      t.datetime :sent_at
      t.datetime :read_at

      t.text :failure_reason

      t.timestamps
    end

    add_index :notifications, :status
    add_index :notifications, :channel
    add_index :notifications, :provider_message_id

    add_index :notifications,
              [ :user_id, :read_at ]

    add_check_constraint :notifications,
                         "num_nonnulls(order_id, service_booking_id) <= 1",
                         name: "notifications_at_most_one_parent_check"
  end
end
