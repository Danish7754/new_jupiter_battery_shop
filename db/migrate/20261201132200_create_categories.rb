class CreateCategories < ActiveRecord::Migration[8.1]
  def change
    create_table :categories do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.text :description

      t.boolean :is_active, null: false, default: true

      t.timestamps
    end

    add_index :categories, :slug, unique: true
  end
end
