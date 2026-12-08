class CreateStockMovements < ActiveRecord::Migration[8.1]
  def change
    create_table :stock_movements do |t|
      t.references :inventory, null: false, foreign_key: true
      t.references :order_item, null: true, foreign_key: true

      t.references :performed_by,
                   null: true,
                   foreign_key: { to_table: :users }

      t.string :movement_type, null: false

      t.integer :quantity_change, null: false, default: 0
      t.integer :reserved_quantity_change, null: false, default: 0

      t.text :notes

      t.timestamps
    end

    add_check_constraint :stock_movements,
                         "quantity_change <> 0 OR reserved_quantity_change <> 0",
                         name: "stock_movements_nonzero_change_check"
  end
end
