class CreateReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :reviews do |t|
      t.references :user,
                   null: false,
                   foreign_key: true

      t.references :order_item,
                   null: true,
                   foreign_key: true

      t.references :service_booking,
                   null: true,
                   foreign_key: true

      t.integer :rating, null: false
      t.text :comment

      t.string :status,
               null: false,
               default: "pending"

      t.references :moderated_by,
                   null: true,
                   foreign_key: { to_table: :users }

      t.datetime :moderated_at

      t.timestamps
    end

    add_index :reviews, :status

    add_index :reviews,
              [ :user_id, :order_item_id ],
              unique: true

    add_index :reviews,
              [ :user_id, :service_booking_id ],
              unique: true

    add_check_constraint :reviews,
                         "rating BETWEEN 1 AND 5",
                         name: "reviews_rating_check"

    add_check_constraint :reviews,
                         "num_nonnulls(order_item_id, service_booking_id) = 1",
                         name: "reviews_exactly_one_parent_check"
  end
end
