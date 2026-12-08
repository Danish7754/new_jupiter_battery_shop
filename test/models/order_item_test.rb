require "test_helper"

class OrderItemTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    user = User.create!(phone: "9876543210")
    @category = Category.create!(name: "Order Item Category")
    @brand = Brand.create!(name: "Order Item Brand")
    @order = create_order(user)
    @product = create_product
  end

  test "order item with valid attributes is valid" do
    assert_predicate build_item, :valid?
  end

  test "order and product are required" do
    %i[order product].each do |attribute|
      assert_invalid_attribute attribute, nil, :blank
    end
  end

  test "order item belongs to order and product" do
    { order: Order, product: Product }.each do |name, model|
      association = OrderItem.reflect_on_association(name)

      assert_equal :belongs_to, association&.macro
      assert_equal model, association.klass
      assert_not association.options[:optional]
    end
  end

  test "order and product have many order items with restricted destruction" do
    [ Order, Product ].each do |model|
      association = model.reflect_on_association(:order_items)

      assert_equal :has_many, association&.macro
      assert_equal OrderItem, association.klass
      assert_equal :restrict_with_error, association.options[:dependent]
    end
  end

  test "persisted associations select the correct order product and line items" do
    item = build_item.tap(&:save!)
    other_order = create_order(@order.user)
    other_product = create_product
    same_order = build_item(product: other_product).tap(&:save!)
    same_product = build_item(order: other_order).tap(&:save!)

    assert_equal @order, item.reload.order
    assert_equal @product, item.product
    assert_equal [ item.id, same_order.id ].sort, @order.reload.order_items.ids.sort
    assert_equal [ item.id, same_product.id ].sort, @product.reload.order_items.ids.sort
  end

  test "snapshot product name and sku reject nil and blank values" do
    %i[product_name sku].each do |attribute|
      [ nil, "   " ].each do |value|
        assert_invalid_attribute attribute, value, :blank
      end
    end
  end

  test "snapshot product name and sku may differ from the current product" do
    item = build_item(product_name: "Earlier Battery Name", sku: "EARLIER-SKU")

    assert_not_equal @product.name, item.product_name
    assert_not_equal @product.sku, item.sku
    assert_predicate item, :valid?
  end

  test "quantity accepts positive integers" do
    assert_predicate build_item(quantity: 1, exchange_quantity: 0, total_price: BigDecimal("100.25")), :valid?
    assert_predicate build_item, :valid?
  end

  test "quantity rejects zero and negative integers" do
    [ 0, -1 ].each do |quantity|
      item = build_item(quantity: quantity, exchange_quantity: 0, unit_price: 0, unit_exchange_discount: 0, total_price: 0)

      assert_invalid item, :quantity, :greater_than
    end
  end

  test "exchange quantity accepts no exchange partial exchange and full exchange" do
    { 0 => "300.75", 1 => "280.65", 3 => "240.45" }.each do |quantity, total|
      item = build_item(exchange_quantity: quantity, total_price: BigDecimal(total))

      assert_predicate item, :valid?
    end
  end

  test "exchange quantity rejects negative integers" do
    item = build_item(exchange_quantity: -1, total_price: BigDecimal("320.85"))

    assert_invalid item, :exchange_quantity, :greater_than_or_equal_to
  end

  test "exchange quantity cannot exceed purchase quantity" do
    item = build_item(exchange_quantity: 4, total_price: BigDecimal("220.35"))

    assert_invalid item, :exchange_quantity, "cannot exceed quantity"
  end

  test "warranty months accepts zero and positive integers" do
    [ 0, 24 ].each do |months|
      assert_predicate build_item(warranty_months: months), :valid?
    end
  end

  test "warranty months rejects negative integers" do
    assert_invalid_attribute :warranty_months, -1, :greater_than_or_equal_to
  end

  test "warranty details accepts nil and text" do
    [ nil, "12 months replacement" ].each do |details|
      assert_predicate build_item(warranty_details: details), :valid?
    end
  end

  { quantity: 3, exchange_quantity: 1, warranty_months: 24 }.each do |attribute, integer|
    test "#{attribute} rejects nil and nonnumeric input" do
      assert_invalid_attribute attribute, nil, :blank
      assert_invalid_attribute attribute, "not-a-number", :not_a_number
    end

    test "#{attribute} rejects fractional input even when the reader casts it to a valid integer" do
      [ "#{integer}.5", BigDecimal("#{integer}.5") ].each do |value|
        item = build_item(attribute => value)

        assert_equal integer, item.public_send(attribute)
        assert_equal value, item.read_attribute_before_type_cast(attribute)
        assert_invalid item, attribute, :not_an_integer
      end
    end
  end

  %i[unit_price unit_exchange_discount total_price].each do |attribute|
    test "#{attribute} rejects negative nil and nonnumeric values" do
      assert_invalid_attribute attribute, BigDecimal("-0.01"), :greater_than_or_equal_to
      assert_invalid_attribute attribute, nil, :blank
      assert_invalid_attribute attribute, "not-a-number", :not_a_number
    end

    test "#{attribute} rejects NaN and both infinities without a validation exception" do
      %w[NaN Infinity -Infinity].each do |value|
        assert_invalid_attribute attribute, BigDecimal(value), "must be a finite number"
      end
    end
  end

  test "consistent zero integer and decimal monetary values are valid" do
    assert_predicate build_item(unit_price: 0, unit_exchange_discount: 0, total_price: 0), :valid?
    assert_predicate build_item(unit_price: 100, unit_exchange_discount: 20, total_price: 280), :valid?
    assert_predicate build_item, :valid?
  end

  test "unit exchange discount cannot exceed unit price" do
    item = build_item(unit_exchange_discount: BigDecimal("100.26"), total_price: BigDecimal("200.49"))

    assert_invalid item, :unit_exchange_discount, "cannot exceed unit price"
  end

  test "unit exchange discount may equal unit price or be zero" do
    full_discount = build_item(exchange_quantity: 3, unit_exchange_discount: BigDecimal("100.25"), total_price: 0)
    no_discount = build_item(unit_exchange_discount: 0, total_price: BigDecimal("300.75"))

    assert_predicate full_discount, :valid?
    assert_predicate no_discount, :valid?
  end

  test "total price must match gross price less the exchange discount once" do
    assert_predicate build_item(total_price: BigDecimal("280.65")), :valid?
    assert_invalid_attribute :total_price, BigDecimal("260.55"), "does not match calculated total"
  end

  {
    "no exchange" => [ 0, "0.00", "300.75", 3, false ],
    "partial exchange" => [ 1, "20.10", "280.65", 2, true ],
    "full exchange" => [ 3, "60.30", "240.45", 0, true ]
  }.each do |scenario, (quantity, discount, net, non_exchange, exchange)|
    test "business helpers calculate exact amounts for #{scenario}" do
      item = build_item(exchange_quantity: quantity, total_price: BigDecimal(net))

      assert_decimal "300.75", item.gross_price
      assert_decimal discount, item.total_exchange_discount
      assert_decimal net, item.calculated_total_price
      assert_equal non_exchange, item.non_exchange_quantity
      assert_equal exchange, item.exchange?
    end
  end

  test "historical product snapshot persists unchanged and valid after catalog updates" do
    snapshot = {
      product_name: @product.name,
      sku: @product.sku,
      warranty_months: @product.warranty_months,
      warranty_details: @product.warranty_details,
      unit_price: @product.selling_price,
      unit_exchange_discount: @product.exchange_discount,
      total_price: BigDecimal("280.65")
    }
    item = build_item(**snapshot).tap(&:save!)

    assert_equal snapshot, item.reload.slice(*snapshot.keys).symbolize_keys

    @product.update!(
      name: "Updated Battery",
      sku: "UPDATED-SKU",
      selling_price: BigDecimal("120.99"),
      exchange_discount: BigDecimal("25.50"),
      warranty_months: 36,
      warranty_details: "36 months replacement"
    )

    assert_equal snapshot, item.reload.slice(*snapshot.keys).symbolize_keys
    assert_predicate item, :valid?
  end

  test "the same product can appear on multiple lines of one order" do
    first = build_item.tap(&:save!)
    second = build_item.tap(&:save!)

    assert_not_equal first.id, second.id
    assert_equal [ first.id, second.id ].sort, @order.order_items.where(product: @product).ids.sort
  end

  test "order items restrict order destruction and preserve the order and its items" do
    item = build_item.tap(&:save!)

    assert_order_items_restrict_destruction @order
    assert_equal @order.id, item.reload.order_id
  end

  test "order items restrict product destruction and preserve the product and its items" do
    item = build_item.tap(&:save!)

    assert_nil @product.inventory
    assert_empty @product.cart_items
    assert_empty @product.product_images
    assert_order_items_restrict_destruction @product
    assert_equal @product.id, item.reload.product_id
  end

  {
    "quantity" => { quantity: 0, exchange_quantity: 0 },
    "exchange_quantity" => { exchange_quantity: -1 },
    "exchange_quantity_limit" => { exchange_quantity: 4 },
    "warranty_months" => { warranty_months: -1 },
    "unit_price" => { unit_price: BigDecimal("-0.01") },
    "unit_exchange_discount" => { unit_exchange_discount: BigDecimal("-0.01") },
    "total_price" => { total_price: BigDecimal("-0.01") }
  }.each do |name, attributes|
    test "database enforces order_items_#{name}_check" do
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, **attributes)

      assert_equal "order_items_#{name}_check", result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    end
  end

  test "database rejects null values in each required order item column" do
    columns = %i[
      order_id product_id product_name sku warranty_months quantity
      exchange_quantity unit_price unit_exchange_discount total_price
    ]

    columns.each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  { order_id: Order, product_id: Product }.each do |column, parent|
    test "database enforces the #{column} foreign key" do
      foreign_key = OrderItem.with_connection do |connection|
        connection.foreign_keys(:order_items).find do |key|
          key.column == column.to_s && key.to_table == parent.table_name
        end
      end
      assert foreign_key, "Expected #{column} to reference #{parent.table_name}"

      result = assert_database_violation(
        ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, column => parent.maximum(:id) + 1
      )

      assert_equal foreign_key.name, result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    end
  end

  test "database permits null warranty details and zero pricing with a positive quantity" do
    result = OrderItem.insert!(database_row(
      warranty_details: nil, quantity: 1, exchange_quantity: 0, unit_price: 0, unit_exchange_discount: 0, total_price: 0
    ), returning: %w[id])
    item = OrderItem.find(result.rows.first.first)

    assert_nil item.warranty_details
    assert_equal 1, item.quantity
    assert_decimal "0", item.unit_price
    assert_decimal "0", item.unit_exchange_discount
    assert_decimal "0", item.total_price
  end

  test "database supplies defaults for omitted warranty months exchange quantity and exchange discount" do
    row = database_row(total_price: BigDecimal("300.75")).except(:warranty_months, :exchange_quantity, :unit_exchange_discount)
    result = OrderItem.insert!(row, returning: %w[warranty_months exchange_quantity unit_exchange_discount])
    warranty_months, exchange_quantity, discount = result.rows.first

    assert_equal 0, warranty_months
    assert_equal 0, exchange_quantity
    assert_decimal "0", discount
  end

  test "database monetary columns are decimals with precision twelve and scale two" do
    columns = OrderItem.with_connection { |connection| connection.columns(:order_items).index_by(&:name) }

    %w[unit_price unit_exchange_discount total_price].each do |name|
      column = columns.fetch(name)

      assert_equal :decimal, column.type
      assert_equal 12, column.precision
      assert_equal 2, column.scale
    end
  end

  private

  def create_order(user)
    Order.create!(
      user: user, order_number: "ORD-#{SecureRandom.hex(8)}",
      fulfillment_type: :pickup, payment_method: :cod, subtotal: 0, total_amount: 0
    )
  end

  def create_product
    suffix = SecureRandom.hex(8)
    Product.create!(
      category: @category, brand: @brand, name: "Order Item Battery #{suffix}", sku: "ITEM-#{suffix}",
      capacity_ah: 150, mrp: 150, selling_price: BigDecimal("100.25"), exchange_discount: BigDecimal("20.10"),
      exchange_available: true, warranty_months: 24, warranty_details: "24 months replacement"
    )
  end

  def valid_line_attributes
    {
      product_name: @product.name, sku: @product.sku, warranty_months: 24, warranty_details: @product.warranty_details,
      quantity: 3, exchange_quantity: 1, unit_price: BigDecimal("100.25"),
      unit_exchange_discount: BigDecimal("20.10"), total_price: BigDecimal("280.65")
    }
  end

  def build_item(**attributes)
    OrderItem.new(valid_line_attributes.merge(order: @order, product: @product).merge(attributes))
  end

  def database_row(**attributes)
    valid_line_attributes.merge(order_id: @order.id, product_id: @product.id).merge(attributes)
  end

  def assert_invalid_attribute(attribute, value, error)
    assert_invalid build_item(attribute => value), attribute, error
  end

  def assert_invalid(item, attribute, error)
    assert_not item.valid?, "Expected #{attribute} to reject #{item.read_attribute_before_type_cast(attribute).inspect}"
    assert item.errors.of_kind?(attribute, error), "Expected #{error.inspect} on #{attribute}, got #{item.errors.to_hash}"
  end

  def assert_decimal(expected, actual)
    assert_instance_of BigDecimal, actual
    assert_equal BigDecimal(expected), actual
  end

  def assert_order_items_restrict_destruction(parent)
    assert_not parent.destroy
    assert parent.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "order items")
    assert parent.class.exists?(parent.id)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = database_row(**attributes)
    error = assert_raises(rails_class) do
      OrderItem.transaction(requires_new: true) { OrderItem.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "order_items", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end
end
