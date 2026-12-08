require "test_helper"

class BatteryExchangeTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  STATUSES = %w[pending collected rejected cancelled].freeze
  DISCOUNT = BigDecimal("20.10")
  DISCOUNT_ERROR = "must match the order item unit exchange discount"

  setup do
    suffix = SecureRandom.hex(8)
    @user = User.create!(phone: "9876543210")
    @product = Product.create!(
      category: Category.create!(name: "Exchange Category"),
      brand: Brand.create!(name: "Exchange Brand"),
      name: "Exchange Battery #{suffix}", sku: "EXCHANGE-#{suffix}",
      capacity_ah: 150, mrp: 150, selling_price: BigDecimal("100.25"),
      exchange_discount: DISCOUNT, exchange_available: true, warranty_months: 24
    )
    @item = create_order_item
  end

  test "belongs to a required order item and reloads the associated purchase line" do
    association = BatteryExchange.reflect_on_association(:order_item)

    assert_equal :belongs_to, association&.macro
    assert_equal OrderItem, association.klass
    assert_equal "order_item_id", association.foreign_key
    assert_not association.options[:optional]
    assert_equal @item, create_exchange.reload.order_item
  end

  test "missing and nonexistent order item references are invalid and cannot persist" do
    [ nil, OrderItem.maximum(:id) + 1 ].each do |id|
      exchange = build_exchange(order_item: nil, order_item_id: id, exchange_value: DISCOUNT)

      assert_invalid exchange, :order_item, :blank
      assert_not exchange.save
      assert_not_predicate exchange, :persisted?
    end
  end

  test "order item has many exchanges with restricted destruction" do
    association = OrderItem.reflect_on_association(:battery_exchanges)

    assert_equal :has_many, association&.macro
    assert_equal BatteryExchange, association.klass
    assert_equal "order_item_id", association.foreign_key
    assert_equal :restrict_with_error, association.options[:dependent]
  end

  test "reverse association returns multiple exchanges for its own item only" do
    first = create_exchange
    second = create_exchange
    other_item = create_order_item
    other = create_exchange(order_item: other_item)

    assert_equal [ first.id, second.id ].sort, @item.reload.battery_exchanges.ids.sort
    assert_equal [ other.id ], other_item.reload.battery_exchanges.ids
  end

  test "status uses the exact string mapping and defaults to pending" do
    assert_equal STATUSES.index_with(&:itself), BatteryExchange.statuses
    assert_equal "pending", BatteryExchange.new.status
  end

  test "all statuses persist with their prefixed predicates and scopes" do
    exchanges = STATUSES.index_with do |status|
      create_exchange(status: status, collected_at: status == "collected" ? reference_time : nil).reload
    end
    scope = BatteryExchange.where(id: exchanges.values.map(&:id))

    exchanges.each do |status, expected|
      assert_equal status, expected.status
      assert_equal [ expected.id ], scope.public_send("status_#{status}").ids
      exchanges.each_value do |exchange|
        assert_equal expected == exchange, exchange.public_send("status_#{status}?")
      end
    end
  end

  test "status rejects unsupported nil and blank values" do
    [ "inspected", nil, "", "   " ].each do |value|
      assert_invalid build_exchange(status: value), :status, :inclusion
    end
  end

  test "capacity accepts nil and persists positive integer and fractional values" do
    assert_nil create_exchange(old_battery_capacity_ah: nil).reload.old_battery_capacity_ah
    { 150 => "150.00", BigDecimal("125.756") => "125.76" }.each do |input, expected|
      exchange = create_exchange(old_battery_capacity_ah: input)

      assert_decimal expected, exchange.reload.old_battery_capacity_ah
    end
  end

  test "capacity rejects zero negative and nonnumeric values" do
    { 0 => :greater_than, BigDecimal("-0.01") => :greater_than, "not-a-number" => :not_a_number }.each do |value, error|
      exchange = build_exchange(old_battery_capacity_ah: value)

      assert_equal value, exchange.old_battery_capacity_ah_before_type_cast
      assert_invalid exchange, :old_battery_capacity_ah, error
    end
  end

  %i[old_battery_capacity_ah exchange_value].each do |attribute|
    test "#{attribute} rejects NaN and both infinities without raising" do
      %w[NaN Infinity -Infinity].each do |value|
        assert_invalid build_exchange(attribute => BigDecimal(value)), attribute, "must be a finite number"
      end
    end
  end

  test "exchange value rejects nil negative and nonnumeric input independently of the discount check" do
    zero_discount_item = create_order_item(discount: 0)
    { nil => :blank, BigDecimal("-0.01") => :greater_than_or_equal_to, "not-a-number" => :not_a_number }.each do |value, error|
      assert_invalid build_exchange(order_item: zero_discount_item, exchange_value: value), :exchange_value, error
    end
  end

  test "exchange value persists matching zero integer and fractional discounts" do
    { 0 => "0.00", 20 => "20.00", DISCOUNT => "20.10" }.each do |value, expected|
      item = create_order_item(discount: value)
      exchange = create_exchange(order_item: item, exchange_value: value)

      assert_decimal expected, exchange.reload.exchange_value
    end
  end

  test "exchange requires an order item with positive exchange quantity" do
    assert_predicate build_exchange, :valid?
    ineligible = create_order_item(exchange_quantity: 0)

    assert_invalid build_exchange(order_item: ineligible), :order_item, "must have a positive exchange quantity"
  end

  test "exchange value cannot be below or above the stored unit discount" do
    [ BigDecimal("20.09"), BigDecimal("20.11") ].each do |value|
      assert_invalid build_exchange(exchange_value: value), :exchange_value, DISCOUNT_ERROR
    end
  end

  test "exchange value follows the historical item discount after a catalog discount change" do
    current_discount = BigDecimal("25.50")
    @product.update!(exchange_discount: current_discount)
    @item.reload

    assert_equal current_discount, @item.product.exchange_discount
    assert_decimal "20.10", @item.unit_exchange_discount
    assert_decimal "20.10", create_exchange(exchange_value: DISCOUNT).reload.exchange_value
    assert_invalid build_exchange(exchange_value: current_discount), :exchange_value, DISCOUNT_ERROR
  end

  test "collected status requires an explicit timestamp and preserves it on reload" do
    exchange = create_exchange
    exchange.status = :collected

    assert_nil exchange.collected_at
    assert_invalid exchange, :collected_at, :blank
    assert_nil exchange.collected_at
    exchange.update!(collected_at: reference_time)
    assert_equal reference_time, exchange.reload.collected_at
  end

  test "optional battery details may be absent" do
    exchange = create_exchange.reload

    %i[old_battery_brand old_battery_type old_battery_capacity_ah old_battery_condition notes].each do |attribute|
      assert_nil exchange.public_send(attribute)
    end
  end

  test "descriptive battery details and notes round trip" do
    details = {
      old_battery_brand: "Sample Battery", old_battery_type: "Flooded lead-acid",
      old_battery_capacity_ah: BigDecimal("145.75"), old_battery_condition: "Cracked casing",
      notes: "Collected from the customer with the new purchase."
    }

    assert_equal details, create_exchange(**details).reload.slice(*details.keys).symbolize_keys
  end

  test "collection helpers distinguish every status from timestamp presence" do
    STATUSES.product([ nil, reference_time ]).each do |status, timestamp|
      exchange = build_exchange(status: status, collected_at: timestamp)
      context = "status=#{status}, collected_at=#{timestamp.inspect}"

      assert_equal status == "pending", exchange.collection_pending?, context
      assert_equal status == "collected" && timestamp.present?, exchange.collection_completed?, context
      assert_equal timestamp.present?, exchange.collection_timestamp_recorded?, context
    end
  end

  test "recent orders by creation time and composes with the pending scope" do
    middle = create_exchange(status: :rejected, created_at: reference_time + 1.hour)
    newest = create_exchange(created_at: reference_time + 2.hours)
    oldest = create_exchange(created_at: reference_time)
    scope = BatteryExchange.where(id: [ middle.id, newest.id, oldest.id ])

    assert_equal [ newest.id, middle.id, oldest.id ], scope.recent.ids
    assert_equal [ newest.id, oldest.id ], scope.status_pending.recent.ids
  end

  test "collected status scope composes with the item association" do
    collected = create_exchange(status: :collected, collected_at: reference_time)
    create_exchange
    create_exchange(order_item: create_order_item, status: :collected, collected_at: reference_time)

    assert_equal [ collected.id ], @item.battery_exchanges.status_collected.ids
  end

  test "individual exchanges retain independent details statuses and the same unit discount" do
    first = create_exchange(old_battery_brand: "First Brand", old_battery_capacity_ah: 150, notes: "First battery")
    original = first.attributes
    second = create_exchange(
      old_battery_brand: "Second Brand", old_battery_capacity_ah: 125, notes: "Second battery",
      status: :collected, collected_at: reference_time
    ).reload

    assert_equal 3, @item.quantity
    assert_equal 2, @item.exchange_quantity
    assert_equal [ first.id, second.id ].sort, @item.battery_exchanges.ids.sort
    assert_equal original, first.reload.attributes
    assert_equal [ "First Brand", BigDecimal("150"), "First battery", "pending" ],
      first.attributes.values_at("old_battery_brand", "old_battery_capacity_ah", "notes", "status")
    assert_equal [ "Second Brand", BigDecimal("125"), "Second battery", "collected" ],
      second.attributes.values_at("old_battery_brand", "old_battery_capacity_ah", "notes", "status")
    assert_equal [ DISCOUNT, DISCOUNT ], [ first.exchange_value, second.exchange_value ]
  end

  test "exchange count can currently exceed the order item exchange quantity" do
    item = create_order_item(exchange_quantity: 1)
    2.times { create_exchange(order_item: item) }

    assert_equal 1, item.reload.exchange_quantity
    assert_equal 2, item.battery_exchanges.count
  end

  test "the exchange association alone restricts order item destruction" do
    exchange = create_exchange

    assert_empty @item.stock_movements
    assert_not @item.destroy
    assert @item.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "battery exchanges")
    assert OrderItem.exists?(@item.id)
    assert_equal @item.id, exchange.reload.order_item_id
  end

  test "creating and changing an exchange preserves purchase quantities totals and payment status" do
    order = @item.order
    order.update!(payment_status: "paid")
    payment = order.payments.create!(payment_method: :cod, status: :paid, amount: order.total_amount)
    payment_snapshot = payment.slice(:status, :amount, :refunded_amount)
    item_fields = %i[quantity exchange_quantity unit_exchange_discount total_price]
    order_fields = %i[subtotal exchange_discount total_amount payment_status]
    item_snapshot = @item.slice(*item_fields)
    order_snapshot = order.slice(*order_fields)

    exchange = create_exchange
    assert_equal item_snapshot, @item.reload.slice(*item_fields)
    assert_equal order_snapshot, order.reload.slice(*order_fields)
    assert_equal payment_snapshot, payment.reload.slice(*payment_snapshot.keys)

    assert_no_difference("order.payments.count") { exchange.update!(status: :rejected, notes: "Rejected at collection") }
    assert_equal item_snapshot, @item.reload.slice(*item_fields)
    assert_equal order_snapshot, order.reload.slice(*order_fields)
    assert_equal payment_snapshot, payment.reload.slice(*payment_snapshot.keys)
  end

  test "database enforces the named positive capacity and nonnegative exchange value checks" do
    [ 0, BigDecimal("-0.01") ].each do |capacity|
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, old_battery_capacity_ah: capacity)

      assert_equal "battery_exchanges_capacity_check", result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    end

    result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, exchange_value: BigDecimal("-0.01"))

    assert_equal "battery_exchanges_value_check", result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database accepts null and positive capacities with zero and positive exchange values" do
    values = [ [ nil, BigDecimal("0") ], [ BigDecimal("125.75"), DISCOUNT ] ]
    rows = values.map { |capacity, value| database_row(old_battery_capacity_ah: capacity, exchange_value: value) }
    result = BatteryExchange.insert_all!(rows, returning: %w[id])

    assert_equal values, BatteryExchange.where(id: result.rows.flatten).order(:id).pluck(:old_battery_capacity_ah, :exchange_value)
  end

  test "database rejects nulls in required business columns" do
    %i[order_item_id exchange_value status].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database enforces the order item foreign key" do
    key = BatteryExchange.with_connection do |connection|
      connection.foreign_keys(:battery_exchanges).find { |foreign_key| foreign_key.column == "order_item_id" }
    end
    assert_equal "order_items", key&.to_table
    result = assert_database_violation(
      ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, order_item_id: OrderItem.maximum(:id) + 1
    )

    assert_equal key.name, result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database supplies pending status for an insert that omits status" do
    result = BatteryExchange.insert!(database_row.except(:status), returning: %w[status])

    assert_equal [ [ "pending" ] ], result.rows
  end

  test "database columns have the approved types nullability and decimal precision" do
    BatteryExchange.with_connection do |connection|
      columns = connection.columns(:battery_exchanges).index_by(&:name)
      types = {
        "id" => :integer, "order_item_id" => :integer, "old_battery_brand" => :string,
        "old_battery_type" => :string, "old_battery_capacity_ah" => :decimal, "old_battery_condition" => :string,
        "exchange_value" => :decimal, "status" => :string, "collected_at" => :datetime, "notes" => :text,
        "created_at" => :datetime, "updated_at" => :datetime
      }
      required = %w[id order_item_id exchange_value status created_at updated_at]

      assert_equal types, columns.transform_values(&:type)
      assert_equal (types.keys - required).sort, columns.values.select(&:null).map(&:name).sort
      assert_equal "id", connection.primary_key(:battery_exchanges)
      %w[id order_item_id].each { |name| assert_equal "bigint", columns.fetch(name).sql_type }
      { "old_battery_capacity_ah" => 8, "exchange_value" => 12 }.each do |name, precision|
        column = columns.fetch(name)

        assert_equal [ precision, 2 ], [ column.precision, column.scale ]
      end
    end
  end

  test "database has nonunique order item and status indexes" do
    indexes = BatteryExchange.with_connection { |connection| connection.indexes(:battery_exchanges) }

    %w[order_item_id status].each do |column|
      index = indexes.find { |entry| entry.name == "index_battery_exchanges_on_#{column}" }

      assert_equal [ column ], index&.columns
      assert_not index.unique
      assert_nil index.where
    end
    assert_empty indexes.select { |index| index.unique && index.columns == [ "order_item_id" ] }
  end

  private

  def reference_time
    Time.zone.local(2026, 1, 15, 10)
  end

  def create_order_item(exchange_quantity: 2, discount: DISCOUNT)
    quantity = 3
    unit_price = @product.selling_price
    subtotal = quantity * unit_price
    exchange_discount = exchange_quantity * discount
    total = subtotal - exchange_discount
    order = Order.create!(
      user: @user, order_number: "EXCHANGE-#{SecureRandom.hex(8)}", fulfillment_type: :pickup,
      payment_method: :cod, subtotal: subtotal, exchange_discount: exchange_discount, total_amount: total
    )
    OrderItem.create!(
      order: order, product: @product, product_name: @product.name, sku: @product.sku,
      quantity: quantity, exchange_quantity: exchange_quantity, warranty_months: @product.warranty_months,
      unit_price: unit_price, unit_exchange_discount: discount, total_price: total
    )
  end

  def build_exchange(order_item: @item, exchange_value: order_item&.unit_exchange_discount, **attributes)
    BatteryExchange.new(order_item: order_item, exchange_value: exchange_value, **attributes)
  end

  def create_exchange(**attributes)
    build_exchange(**attributes).tap(&:save!)
  end

  def assert_invalid(exchange, attribute, error)
    assert_not exchange.valid?, "Expected #{attribute} to reject #{exchange.read_attribute_before_type_cast(attribute).inspect}"
    assert exchange.errors.of_kind?(attribute, error), "Expected #{error.inspect} on #{attribute}, got #{exchange.errors.to_hash}"
  end

  def assert_decimal(expected, actual)
    assert_instance_of BigDecimal, actual
    assert_equal BigDecimal(expected), actual
  end

  def database_row(**attributes)
    { order_item_id: @item.id, exchange_value: DISCOUNT, status: "pending" }.merge(attributes)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    error = assert_raises(rails_class) do
      BatteryExchange.transaction(requires_new: true) { BatteryExchange.insert!(database_row(**attributes)) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "battery_exchanges", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end
end
