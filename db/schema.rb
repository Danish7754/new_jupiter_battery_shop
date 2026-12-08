# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_08_080249) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "addresses", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "full_name", null: false
    t.string "phone", null: false
    t.string "address_line_1", null: false
    t.string "address_line_2"
    t.string "landmark"
    t.string "city", null: false
    t.string "state", null: false
    t.string "pincode", null: false
    t.string "address_type", null: false
    t.boolean "is_default", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_addresses_on_default_user", unique: true, where: "(is_default = true)"
    t.index ["user_id"], name: "index_addresses_on_user_id"
  end

  create_table "battery_exchanges", force: :cascade do |t|
    t.bigint "order_item_id", null: false
    t.string "old_battery_brand"
    t.string "old_battery_type"
    t.decimal "old_battery_capacity_ah", precision: 8, scale: 2
    t.string "old_battery_condition"
    t.decimal "exchange_value", precision: 12, scale: 2, null: false
    t.string "status", default: "pending", null: false
    t.datetime "collected_at"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_item_id"], name: "index_battery_exchanges_on_order_item_id"
    t.index ["status"], name: "index_battery_exchanges_on_status"
    t.check_constraint "exchange_value >= 0::numeric", name: "battery_exchanges_value_check"
    t.check_constraint "old_battery_capacity_ah > 0::numeric", name: "battery_exchanges_capacity_check"
  end

  create_table "brands", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_brands_on_slug", unique: true
  end

  create_table "cart_items", force: :cascade do |t|
    t.bigint "cart_id", null: false
    t.bigint "product_id", null: false
    t.integer "quantity", default: 1, null: false
    t.integer "exchange_quantity", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cart_id", "product_id"], name: "index_cart_items_on_cart_id_and_product_id", unique: true
    t.index ["product_id"], name: "index_cart_items_on_product_id"
    t.check_constraint "exchange_quantity <= quantity", name: "cart_items_exchange_quantity_limit_check"
    t.check_constraint "exchange_quantity >= 0", name: "cart_items_exchange_quantity_check"
    t.check_constraint "quantity > 0", name: "cart_items_quantity_check"
  end

  create_table "carts", force: :cascade do |t|
    t.bigint "user_id"
    t.string "session_token", null: false
    t.string "status", default: "active", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["session_token"], name: "index_carts_on_session_token", unique: true
    t.index ["user_id"], name: "index_carts_on_user_id"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying, 'converted'::character varying, 'abandoned'::character varying]::text[])", name: "carts_status_check"
  end

  create_table "categories", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_categories_on_slug", unique: true
  end

  create_table "inventories", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.integer "quantity", default: 0, null: false
    t.integer "reserved_quantity", default: 0, null: false
    t.integer "low_stock_threshold", default: 5, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id"], name: "index_inventories_on_product_id", unique: true
    t.check_constraint "low_stock_threshold >= 0", name: "inventories_low_stock_threshold_check"
    t.check_constraint "quantity >= 0", name: "inventories_quantity_check"
    t.check_constraint "reserved_quantity <= quantity", name: "inventories_reserved_quantity_limit_check"
    t.check_constraint "reserved_quantity >= 0", name: "inventories_reserved_quantity_check"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "order_id"
    t.bigint "service_booking_id"
    t.string "title", null: false
    t.text "message", null: false
    t.string "channel", null: false
    t.string "status", default: "pending", null: false
    t.string "provider_message_id"
    t.datetime "sent_at"
    t.datetime "read_at"
    t.text "failure_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["channel"], name: "index_notifications_on_channel"
    t.index ["order_id"], name: "index_notifications_on_order_id"
    t.index ["provider_message_id"], name: "index_notifications_on_provider_message_id"
    t.index ["service_booking_id"], name: "index_notifications_on_service_booking_id"
    t.index ["status"], name: "index_notifications_on_status"
    t.index ["user_id", "read_at"], name: "index_notifications_on_user_id_and_read_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
    t.check_constraint "num_nonnulls(order_id, service_booking_id) <= 1", name: "notifications_at_most_one_parent_check"
  end

  create_table "order_items", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "product_id", null: false
    t.string "product_name", null: false
    t.string "sku", null: false
    t.integer "warranty_months", default: 0, null: false
    t.text "warranty_details"
    t.integer "quantity", null: false
    t.integer "exchange_quantity", default: 0, null: false
    t.decimal "unit_price", precision: 12, scale: 2, null: false
    t.decimal "unit_exchange_discount", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "total_price", precision: 12, scale: 2, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_order_items_on_order_id"
    t.index ["product_id"], name: "index_order_items_on_product_id"
    t.check_constraint "exchange_quantity <= quantity", name: "order_items_exchange_quantity_limit_check"
    t.check_constraint "exchange_quantity >= 0", name: "order_items_exchange_quantity_check"
    t.check_constraint "quantity > 0", name: "order_items_quantity_check"
    t.check_constraint "total_price >= 0::numeric", name: "order_items_total_price_check"
    t.check_constraint "unit_exchange_discount >= 0::numeric", name: "order_items_unit_exchange_discount_check"
    t.check_constraint "unit_price >= 0::numeric", name: "order_items_unit_price_check"
    t.check_constraint "warranty_months >= 0", name: "order_items_warranty_months_check"
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "address_id"
    t.bigint "service_area_id"
    t.string "order_number", null: false
    t.string "fulfillment_type", null: false
    t.jsonb "delivery_address"
    t.decimal "subtotal", precision: 12, scale: 2, null: false
    t.decimal "exchange_discount", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "delivery_charge", precision: 12, scale: 2, default: "0.0", null: false
    t.decimal "total_amount", precision: 12, scale: 2, null: false
    t.string "payment_method", null: false
    t.string "payment_status", default: "pending", null: false
    t.string "order_status", default: "pending", null: false
    t.text "customer_notes"
    t.datetime "reservation_expires_at"
    t.datetime "placed_at"
    t.datetime "delivered_at"
    t.datetime "picked_up_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["address_id"], name: "index_orders_on_address_id"
    t.index ["order_number"], name: "index_orders_on_order_number", unique: true
    t.index ["service_area_id"], name: "index_orders_on_service_area_id"
    t.index ["user_id"], name: "index_orders_on_user_id"
    t.check_constraint "delivery_charge >= 0::numeric", name: "orders_delivery_charge_check"
    t.check_constraint "exchange_discount >= 0::numeric", name: "orders_exchange_discount_check"
    t.check_constraint "subtotal >= 0::numeric", name: "orders_subtotal_check"
    t.check_constraint "total_amount >= 0::numeric", name: "orders_total_amount_check"
  end

  create_table "otp_verifications", force: :cascade do |t|
    t.string "phone", null: false
    t.string "otp_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "verified_at"
    t.datetime "consumed_at"
    t.integer "attempts", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["phone"], name: "index_otp_verifications_on_phone"
  end

  create_table "payments", force: :cascade do |t|
    t.bigint "order_id"
    t.bigint "service_booking_id"
    t.string "payment_method", null: false
    t.string "payment_gateway"
    t.string "gateway_order_id"
    t.string "transaction_id"
    t.decimal "amount", precision: 12, scale: 2, null: false
    t.decimal "refunded_amount", precision: 12, scale: 2, default: "0.0", null: false
    t.string "status", default: "pending", null: false
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gateway_order_id"], name: "index_payments_on_gateway_order_id"
    t.index ["order_id"], name: "index_payments_on_order_id"
    t.index ["service_booking_id"], name: "index_payments_on_service_booking_id"
    t.index ["status"], name: "index_payments_on_status"
    t.index ["transaction_id"], name: "index_payments_on_transaction_id"
    t.check_constraint "amount >= 0::numeric", name: "payments_amount_check"
    t.check_constraint "num_nonnulls(order_id, service_booking_id) = 1", name: "payments_exactly_one_parent_check"
    t.check_constraint "refunded_amount <= amount", name: "payments_refund_limit_check"
    t.check_constraint "refunded_amount >= 0::numeric", name: "payments_refunded_amount_check"
  end

  create_table "product_images", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.integer "position", default: 1, null: false
    t.boolean "is_primary", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id", "position"], name: "index_product_images_on_product_id_and_position"
    t.index ["product_id"], name: "index_product_images_on_primary_product", unique: true, where: "(is_primary = true)"
    t.index ["product_id"], name: "index_product_images_on_product_id"
    t.check_constraint "\"position\" > 0", name: "product_images_position_check"
  end

  create_table "products", force: :cascade do |t|
    t.bigint "category_id", null: false
    t.bigint "brand_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "sku", null: false
    t.string "model_number"
    t.text "description"
    t.decimal "capacity_ah", precision: 10, scale: 2, null: false
    t.decimal "voltage", precision: 6, scale: 2
    t.string "battery_type"
    t.decimal "mrp", precision: 12, scale: 2, null: false
    t.decimal "selling_price", precision: 12, scale: 2, null: false
    t.decimal "exchange_discount", precision: 12, scale: 2, default: "0.0", null: false
    t.boolean "exchange_available", default: false, null: false
    t.integer "warranty_months"
    t.text "warranty_details"
    t.jsonb "specifications", default: {}, null: false
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["brand_id"], name: "index_products_on_brand_id"
    t.index ["capacity_ah"], name: "index_products_on_capacity_ah"
    t.index ["category_id"], name: "index_products_on_category_id"
    t.index ["selling_price"], name: "index_products_on_selling_price"
    t.index ["sku"], name: "index_products_on_sku", unique: true
    t.index ["slug"], name: "index_products_on_slug", unique: true
    t.check_constraint "capacity_ah > 0::numeric", name: "products_capacity_check"
    t.check_constraint "exchange_discount <= selling_price", name: "products_exchange_limit_check"
    t.check_constraint "exchange_discount >= 0::numeric", name: "products_exchange_discount_check"
    t.check_constraint "mrp >= 0::numeric", name: "products_mrp_check"
    t.check_constraint "mrp >= selling_price", name: "products_price_comparison_check"
    t.check_constraint "selling_price >= 0::numeric", name: "products_selling_price_check"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "order_item_id"
    t.bigint "service_booking_id"
    t.integer "rating", null: false
    t.text "comment"
    t.string "status", default: "pending", null: false
    t.bigint "moderated_by_id"
    t.datetime "moderated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["moderated_by_id"], name: "index_reviews_on_moderated_by_id"
    t.index ["order_item_id"], name: "index_reviews_on_order_item_id"
    t.index ["service_booking_id"], name: "index_reviews_on_service_booking_id"
    t.index ["status"], name: "index_reviews_on_status"
    t.index ["user_id", "order_item_id"], name: "index_reviews_on_user_id_and_order_item_id", unique: true
    t.index ["user_id", "service_booking_id"], name: "index_reviews_on_user_id_and_service_booking_id", unique: true
    t.index ["user_id"], name: "index_reviews_on_user_id"
    t.check_constraint "num_nonnulls(order_item_id, service_booking_id) = 1", name: "reviews_exactly_one_parent_check"
    t.check_constraint "rating >= 1 AND rating <= 5", name: "reviews_rating_check"
  end

  create_table "service_areas", force: :cascade do |t|
    t.string "area_name", null: false
    t.string "city", null: false
    t.string "pincode", null: false
    t.boolean "delivery_available", default: false, null: false
    t.boolean "service_available", default: false, null: false
    t.decimal "delivery_charge", precision: 12, scale: 2, default: "0.0", null: false
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["city", "pincode", "area_name"], name: "index_service_areas_on_city_and_pincode_and_area_name", unique: true
    t.index ["pincode"], name: "index_service_areas_on_pincode"
    t.check_constraint "delivery_charge >= 0::numeric", name: "service_areas_delivery_charge_check"
  end

  create_table "service_bookings", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "service_type_id", null: false
    t.bigint "service_area_id", null: false
    t.bigint "requested_slot_id", null: false
    t.bigint "service_slot_id"
    t.bigint "address_id"
    t.bigint "confirmed_by_id"
    t.string "booking_number", null: false
    t.jsonb "service_address", null: false
    t.string "vehicle_type"
    t.string "vehicle_model"
    t.text "battery_details"
    t.text "customer_notes"
    t.text "admin_notes"
    t.decimal "estimated_price", precision: 12, scale: 2
    t.decimal "final_price", precision: 12, scale: 2
    t.string "payment_status", default: "pending", null: false
    t.string "booking_status", default: "pending", null: false
    t.datetime "confirmed_at"
    t.datetime "completed_at"
    t.text "rejection_reason"
    t.text "reschedule_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["address_id"], name: "index_service_bookings_on_address_id"
    t.index ["booking_number"], name: "index_service_bookings_on_booking_number", unique: true
    t.index ["booking_status"], name: "index_service_bookings_on_booking_status"
    t.index ["confirmed_by_id"], name: "index_service_bookings_on_confirmed_by_id"
    t.index ["payment_status"], name: "index_service_bookings_on_payment_status"
    t.index ["requested_slot_id"], name: "index_service_bookings_on_requested_slot_id"
    t.index ["service_area_id"], name: "index_service_bookings_on_service_area_id"
    t.index ["service_slot_id"], name: "index_service_bookings_on_service_slot_id"
    t.index ["service_type_id"], name: "index_service_bookings_on_service_type_id"
    t.index ["user_id"], name: "index_service_bookings_on_user_id"
    t.check_constraint "estimated_price >= 0::numeric", name: "service_bookings_estimated_price_check"
    t.check_constraint "final_price >= 0::numeric", name: "service_bookings_final_price_check"
  end

  create_table "service_slots", force: :cascade do |t|
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.integer "max_bookings", null: false
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["starts_at", "ends_at"], name: "index_service_slots_on_starts_at_and_ends_at", unique: true
    t.index ["starts_at"], name: "index_service_slots_on_starts_at"
    t.check_constraint "ends_at > starts_at", name: "service_slots_time_range_check"
    t.check_constraint "max_bookings > 0", name: "service_slots_max_bookings_check"
  end

  create_table "service_types", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.decimal "base_price", precision: 12, scale: 2, null: false
    t.integer "duration_minutes", null: false
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_service_types_on_slug", unique: true
    t.check_constraint "base_price >= 0::numeric", name: "service_types_base_price_check"
    t.check_constraint "duration_minutes > 0", name: "service_types_duration_minutes_check"
  end

  create_table "stock_movements", force: :cascade do |t|
    t.bigint "inventory_id", null: false
    t.bigint "order_item_id"
    t.bigint "performed_by_id"
    t.string "movement_type", null: false
    t.integer "quantity_change", default: 0, null: false
    t.integer "reserved_quantity_change", default: 0, null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inventory_id"], name: "index_stock_movements_on_inventory_id"
    t.index ["order_item_id"], name: "index_stock_movements_on_order_item_id"
    t.index ["performed_by_id"], name: "index_stock_movements_on_performed_by_id"
    t.check_constraint "quantity_change <> 0 OR reserved_quantity_change <> 0", name: "stock_movements_nonzero_change_check"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.string "phone"
    t.string "email"
    t.string "password_digest"
    t.string "role", default: "customer", null: false
    t.string "status", default: "active", null: false
    t.datetime "phone_verified_at"
    t.datetime "last_login_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["phone"], name: "index_users_on_phone", unique: true
    t.check_constraint "role::text <> 'admin'::text OR password_digest IS NOT NULL", name: "users_admin_password_check"
    t.check_constraint "role::text = ANY (ARRAY['customer'::character varying, 'admin'::character varying]::text[])", name: "users_role_check"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying, 'inactive'::character varying]::text[])", name: "users_status_check"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "addresses", "users"
  add_foreign_key "battery_exchanges", "order_items"
  add_foreign_key "cart_items", "carts"
  add_foreign_key "cart_items", "products"
  add_foreign_key "carts", "users"
  add_foreign_key "inventories", "products"
  add_foreign_key "notifications", "orders"
  add_foreign_key "notifications", "service_bookings"
  add_foreign_key "notifications", "users"
  add_foreign_key "order_items", "orders"
  add_foreign_key "order_items", "products"
  add_foreign_key "orders", "addresses"
  add_foreign_key "orders", "service_areas"
  add_foreign_key "orders", "users"
  add_foreign_key "payments", "orders"
  add_foreign_key "payments", "service_bookings"
  add_foreign_key "product_images", "products"
  add_foreign_key "products", "brands"
  add_foreign_key "products", "categories"
  add_foreign_key "reviews", "order_items"
  add_foreign_key "reviews", "service_bookings"
  add_foreign_key "reviews", "users"
  add_foreign_key "reviews", "users", column: "moderated_by_id"
  add_foreign_key "service_bookings", "addresses"
  add_foreign_key "service_bookings", "service_areas"
  add_foreign_key "service_bookings", "service_slots"
  add_foreign_key "service_bookings", "service_slots", column: "requested_slot_id"
  add_foreign_key "service_bookings", "service_types"
  add_foreign_key "service_bookings", "users"
  add_foreign_key "service_bookings", "users", column: "confirmed_by_id"
  add_foreign_key "stock_movements", "inventories"
  add_foreign_key "stock_movements", "order_items"
  add_foreign_key "stock_movements", "users", column: "performed_by_id"
end
