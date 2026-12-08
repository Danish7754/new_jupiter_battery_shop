class CreateServiceTypes < ActiveRecord::Migration[8.1]
  def change
    create_table :service_types do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.text :description

      t.decimal :base_price,
                precision: 12,
                scale: 2,
                null: false

      t.integer :duration_minutes, null: false
      t.boolean :is_active, null: false, default: true

      t.timestamps
    end

    add_index :service_types, :slug, unique: true

    add_check_constraint :service_types,
                         "base_price >= 0",
                         name: "service_types_base_price_check"

    add_check_constraint :service_types,
                         "duration_minutes > 0",
                         name: "service_types_duration_minutes_check"
  end
end
