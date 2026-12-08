class CreateAddresses < ActiveRecord::Migration[8.1]
  def change
    create_table :addresses do |t|
      t.references :user, null: false, foreign_key: true

      t.string :full_name, null: false
      t.string :phone, null: false
      t.string :address_line_1, null: false
      t.string :address_line_2
      t.string :landmark
      t.string :city, null: false
      t.string :state, null: false
      t.string :pincode, null: false
      t.string :address_type, null: false
      t.boolean :is_default, null: false, default: false

      t.timestamps
    end

    add_index :addresses,
              :user_id,
              unique: true,
              where: "is_default = TRUE",
              name: "index_addresses_on_default_user"
  end
end
