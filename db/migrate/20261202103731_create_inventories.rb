class CreateInventories < ActiveRecord::Migration[8.1]
  def change
    create_table :inventories do |t|
      t.references :product,null: false,foreign_key: true,index: { unique: true }

      t.integer :quantity, null: false, default: 0
      t.integer :reserved_quantity, null: false, default: 0
      t.integer :low_stock_threshold, null: false, default: 5

      t.timestamps
    end

    add_check_constraint :inventories,"quantity >= 0",name: "inventories_quantity_check"

    add_check_constraint :inventories, "reserved_quantity >= 0", name: "inventories_reserved_quantity_check"

    add_check_constraint :inventories,"reserved_quantity <= quantity",name: "inventories_reserved_quantity_limit_check"

    add_check_constraint :inventories,"low_stock_threshold >= 0",name: "inventories_low_stock_threshold_check"
  end
end
