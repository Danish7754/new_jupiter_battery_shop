class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name
      t.string :phone
      t.string :email
      t.string :password_digest

      t.string :role, null: false, default: "customer"
      t.string :status, null: false, default: "active"

      t.datetime :phone_verified_at
      t.datetime :last_login_at

      t.timestamps
    end

    add_index :users, :phone, unique: true
    add_index :users, :email, unique: true

    add_check_constraint :users,
      "role IN ('customer', 'admin')",
      name: "users_role_check"

    add_check_constraint :users,
      "status IN ('active', 'inactive')",
      name: "users_status_check"

    add_check_constraint :users,
      "role != 'admin' OR password_digest IS NOT NULL",
      name: "users_admin_password_check"
  end
end
