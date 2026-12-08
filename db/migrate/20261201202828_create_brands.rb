class CreateBrands < ActiveRecord::Migration[8.1]
  def change
    create_table :brands do |t|
      t.string :name, null: false
      t.string :slug, null: false

      t.boolean :is_active, null: false, default: true

      t.timestamps
    end

    add_index :brands, :slug, unique: true
  end
end
