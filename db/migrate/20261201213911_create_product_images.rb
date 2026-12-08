class CreateProductImages < ActiveRecord::Migration[8.1]
  def change
    create_table :product_images do |t|
      t.references :product, null: false, foreign_key: true

      t.integer :position, null: false, default: 1
      t.boolean :is_primary, null: false, default: false

      t.timestamps
    end

    add_index :product_images,
              [:product_id, :position]

    add_index :product_images,
              :product_id,
              unique: true,
              where: "is_primary = TRUE",
              name: "index_product_images_on_primary_product"

    add_check_constraint :product_images,
                         "position > 0",
                         name: "product_images_position_check"
  end
end
