class CreateCarts < ActiveRecord::Migration[8.1]
  def change
    create_table :carts do |t|
      t.references :user,null: true,foreign_key: true

      t.string :session_token, null: false
      t.string :status, null: false, default: "active"

      t.timestamps
    end

    add_index :carts, :session_token, unique: true

    add_check_constraint :carts,"status IN ('active', 'converted', 'abandoned')",name: "carts_status_check"
  end
end

