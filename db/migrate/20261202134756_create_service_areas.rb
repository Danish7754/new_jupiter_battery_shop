class CreateServiceAreas < ActiveRecord::Migration[8.1]
  def change
    create_table :service_areas do |t|
      t.string :area_name, null: false
      t.string :city, null: false
      t.string :pincode, null: false

      t.boolean :delivery_available,null: false,default: false

      t.boolean :service_available,null: false,default: false

      t.decimal :delivery_charge,precision: 12,scale: 2,null: false,default: 0

      t.boolean :is_active,null: false,default: true

      t.timestamps
    end

    add_index :service_areas,[:city, :pincode, :area_name],unique: true

    add_index :service_areas, :pincode

    add_check_constraint :service_areas,"delivery_charge >= 0",name: "service_areas_delivery_charge_check"
  end
end

