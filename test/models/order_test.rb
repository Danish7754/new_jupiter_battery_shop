require "test_helper"

class OrderTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    suffix = SecureRandom.hex(8)
    @user = User.create!(phone: "9#{suffix.hex.to_s.last(9).rjust(9, "0")}")
    @address = create_address(@user)
    @service_area = ServiceArea.create!(
      area_name: "Order Area #{suffix}",
      city: "Order City",
      pincode: "560001",
      delivery_available: true,
      delivery_charge: BigDecimal("5.00")
    )
  end

  # Associations

  test "order with valid attributes is valid" do
    assert_predicate build_order, :valid?
  end

  test "user is required" do
    order = build_order(user: nil)

    assert_not order.valid?
    assert order.errors.of_kind?(:user, :blank)
  end

  test "address is optional" do
    assert_predicate build_order(address: nil), :valid?
  end

  test "service area is optional" do
    assert_predicate build_order(service_area: nil), :valid?
  end

  test "order belongs to user address and service area with the expected optional settings" do
    user = Order.reflect_on_association(:user)
    address = Order.reflect_on_association(:address)
    service_area = Order.reflect_on_association(:service_area)

    assert_equal :belongs_to, user&.macro
    assert_equal User, user.klass
    assert_not user.options[:optional]
    assert_equal :belongs_to, address&.macro
    assert_equal Address, address.klass
    assert_equal true, address.options[:optional]
    assert_equal :belongs_to, service_area&.macro
    assert_equal ServiceArea, service_area.klass
    assert_equal true, service_area.options[:optional]
  end

  test "parent models have many orders with the expected deletion behavior" do
    expectations = {
      User => :restrict_with_error,
      Address => :nullify,
      ServiceArea => :restrict_with_error
    }

    expectations.each do |model, dependent|
      association = model.reflect_on_association(:orders)

      assert_equal :has_many, association&.macro
      assert_equal Order, association.klass
      assert_equal dependent, association.options[:dependent]
    end
  end

  test "persisted associations return the correct records" do
    order = create_order

    assert_equal @user, order.reload.user
    assert_equal @address, order.address
    assert_equal @service_area, order.service_area
    assert_equal [ order ], @user.reload.orders.to_a
    assert_equal [ order ], @address.reload.orders.to_a
    assert_equal [ order ], @service_area.reload.orders.to_a
  end

  # Order number

  test "order number rejects nil and blank values" do
    [ nil, "   " ].each do |value|
      order = build_order(order_number: value)

      assert_not order.valid?
      assert order.errors.of_kind?(:order_number, :blank)
    end
  end

  test "duplicate order numbers are rejected" do
    existing = create_order
    duplicate = build_order(order_number: existing.order_number)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:order_number, :taken)
  end

  test "distinct order numbers are accepted without automatic generation" do
    first = create_order
    second = create_order

    assert_not_equal first.order_number, second.order_number
    assert_nil Order.new.order_number
  end

  # Fulfillment type

  test "fulfillment type accepts delivery and pickup" do
    assert_predicate build_order(fulfillment_type: :delivery), :valid?
    assert_predicate build_pickup_order, :valid?
  end

  test "fulfillment type rejects invalid nil and blank values" do
    [ "courier", nil, "" ].each do |value|
      order = build_order(fulfillment_type: value)

      assert_not order.valid?
      assert order.errors.of_kind?(:fulfillment_type, :inclusion)
    end
  end

  test "fulfillment type has the exact string backed enum mapping and predicates" do
    assert_equal({ "delivery" => "delivery", "pickup" => "pickup" }, Order.fulfillment_types)
    assert_predicate build_order(fulfillment_type: :delivery), :delivery?
    assert_predicate build_pickup_order, :pickup?
  end

  test "delivery and pickup scopes return persisted matching orders" do
    delivery = create_order(fulfillment_type: :delivery)
    pickup = create_pickup_order
    orders = Order.where(id: [ delivery.id, pickup.id ])

    assert_equal [ delivery.id ], orders.delivery.ids
    assert_equal [ pickup.id ], orders.pickup.ids
  end

  # Payment method

  test "payment method accepts cod and online" do
    assert_predicate build_order(payment_method: :cod), :valid?
    assert_predicate build_order(payment_method: :online), :valid?
  end

  test "payment method rejects invalid nil and blank values" do
    [ "cash", nil, "" ].each do |value|
      order = build_order(payment_method: value)

      assert_not order.valid?
      assert order.errors.of_kind?(:payment_method, :inclusion)
    end
  end

  test "payment method has the exact string backed enum mapping and predicates" do
    assert_equal({ "cod" => "cod", "online" => "online" }, Order.payment_methods)
    assert_predicate build_order(payment_method: :cod), :cod?
    assert_predicate build_order(payment_method: :online), :online?
  end

  test "cod and online scopes return persisted matching orders" do
    cod = create_order(payment_method: :cod)
    online = create_order(payment_method: :online)
    orders = Order.where(id: [ cod.id, online.id ])

    assert_equal [ cod.id ], orders.cod.ids
    assert_equal [ online.id ], orders.online.ids
  end

  # Order and payment statuses

  test "new orders default both statuses to pending" do
    order = Order.new

    assert_equal "pending", order.order_status
    assert_equal "pending", order.payment_status
  end

  test "order and payment statuses reject nil and blank values" do
    %i[order_status payment_status].each do |attribute|
      [ nil, "   " ].each do |value|
        order = build_order(attribute => value)

        assert_not order.valid?
        assert order.errors.of_kind?(attribute, :blank)
      end
    end
  end

  test "unknown nonblank order and payment statuses are accepted" do
    order = build_order(order_status: "custom-order-state", payment_status: "custom-payment-state")

    assert_predicate order, :valid?
  end

  # Monetary validations and business rules

  test "monetary attributes reject negative values" do
    assert_each_invalid_monetary_value(BigDecimal("-0.01"))
  end

  test "monetary attributes reject nil values" do
    assert_each_invalid_monetary_value(nil)
  end

  test "monetary attributes reject nonnumeric values" do
    assert_each_invalid_monetary_value("not-a-number")
  end

  test "monetary attributes reject NaN without raising unexpected exceptions" do
    assert_each_invalid_monetary_value(BigDecimal("NaN"))
  end

  test "monetary attributes reject positive infinity without raising unexpected exceptions" do
    assert_each_invalid_monetary_value(BigDecimal("Infinity"))
  end

  test "monetary attributes reject negative infinity without raising unexpected exceptions" do
    assert_each_invalid_monetary_value(BigDecimal("-Infinity"))
  end

  test "internally consistent zero integer and decimal amounts are accepted" do
    amounts = [
      { subtotal: 0, exchange_discount: 0, delivery_charge: 0, total_amount: 0 },
      { subtotal: 100, exchange_discount: 20, delivery_charge: 10, total_amount: 90 },
      {
        subtotal: BigDecimal("100.75"),
        exchange_discount: BigDecimal("10.25"),
        delivery_charge: BigDecimal("5.50"),
        total_amount: BigDecimal("96.00")
      }
    ]

    amounts.each do |attributes|
      assert_predicate build_order(attributes), :valid?
    end
  end

  test "exchange discount cannot exceed subtotal" do
    order = build_order(subtotal: 10, exchange_discount: 11, delivery_charge: 0, total_amount: 0)

    assert_not order.valid?
    assert_includes order.errors[:exchange_discount], "cannot exceed subtotal"
  end

  test "exchange discount equal to subtotal and zero exchange discount are accepted" do
    assert_predicate build_order(subtotal: 10, exchange_discount: 10, delivery_charge: 0, total_amount: 0), :valid?
    assert_predicate build_order(subtotal: 10, exchange_discount: 0, delivery_charge: 0, total_amount: 10), :valid?
  end

  test "correct total amount is accepted and incorrect total amount is rejected" do
    assert_predicate build_order(total_amount: BigDecimal("95.00")), :valid?

    order = build_order(total_amount: BigDecimal("95.01"))

    assert_not order.valid?
    assert_includes order.errors[:total_amount], "does not match calculated total"
  end

  test "calculated total uses exact BigDecimal arithmetic" do
    order = build_order(
      subtotal: BigDecimal("100.75"),
      exchange_discount: BigDecimal("10.25"),
      delivery_charge: BigDecimal("5.50"),
      total_amount: BigDecimal("96.00")
    )

    assert_instance_of BigDecimal, order.calculated_total
    assert_equal BigDecimal("96.00"), order.calculated_total
  end

  test "shop pickup requires zero delivery charge" do
    assert_predicate build_pickup_order, :valid?

    order = build_pickup_order(delivery_charge: 1, total_amount: 91)

    assert_not order.valid?
    assert_includes order.errors[:delivery_charge], "must be zero for shop pickup"
  end

  test "delivery accepts a valid positive delivery charge" do
    assert_predicate build_order(delivery_charge: BigDecimal("7.50"), total_amount: BigDecimal("97.50")), :valid?
  end

  # Address ownership and historical data

  test "an address belonging to the order customer is accepted" do
    assert_predicate build_order(address: @address), :valid?
  end

  test "an address belonging to another user is rejected" do
    other_user = create_user
    other_address = create_address(other_user)
    order = build_order(address: other_address)

    assert_not order.valid?
    assert_includes order.errors[:address], "must belong to the order customer"
  end

  test "an order without an address remains valid under the current contract" do
    assert_predicate build_order(address: nil), :valid?
  end

  test "delivery address JSONB persists and reloads correctly" do
    snapshot = delivery_snapshot
    order = create_order(delivery_address: snapshot)

    assert_equal snapshot, order.reload.delivery_address
  end

  test "updating the saved address does not modify the stored delivery snapshot" do
    snapshot = delivery_snapshot
    order = create_order(delivery_address: snapshot)

    @address.update!(address_line_1: "99 Changed Road", city: "Changed City")

    assert_equal snapshot, order.reload.delivery_address
  end

  test "destroying the saved address nullifies its reference and preserves order and snapshot" do
    snapshot = delivery_snapshot
    order = create_order(delivery_address: snapshot)

    @address.destroy!

    assert Order.exists?(order.id)
    assert_nil order.reload.address_id
    assert_equal snapshot, order.delivery_address
  end

  # Restricted deletion behavior

  test "user destruction is restricted specifically by its orders association" do
    user = create_user
    order = create_order(user: user, address: nil)

    assert_empty user.addresses
    assert_empty user.carts
    assert_not user.destroy
    assert user.errors.of_kind?(:base, :"restrict_dependent_destroy.has_many")
    assert User.exists?(user.id)
    assert Order.exists?(order.id)
  end

  test "service area destruction is restricted by its orders association" do
    service_area = ServiceArea.create!(area_name: "Restricted Area", city: "Order City", pincode: "560002")
    order = create_order(service_area: service_area)

    assert_not service_area.destroy
    assert service_area.errors.of_kind?(:base, :"restrict_dependent_destroy.has_many")
    assert ServiceArea.exists?(service_area.id)
    assert Order.exists?(order.id)
  end

  # PostgreSQL constraints and schema

  test "database rejects duplicate order numbers" do
    existing = create_order
    result = assert_database_violation(
      ActiveRecord::RecordNotUnique,
      PG::UniqueViolation,
      order_number: existing.order_number
    )

    assert_equal "index_orders_on_order_number", constraint_name(result)
  end

  test "database rejects each negative monetary amount with its exact named check" do
    {
      subtotal: "orders_subtotal_check",
      exchange_discount: "orders_exchange_discount_check",
      delivery_charge: "orders_delivery_charge_check",
      total_amount: "orders_total_amount_check"
    }.each do |attribute, expected_constraint|
      result = assert_database_violation(
        ActiveRecord::CheckViolation,
        PG::CheckViolation,
        attribute => BigDecimal("-0.01")
      )

      assert_equal expected_constraint, constraint_name(result)
    end
  end

  test "database rejects null values in every required order column" do
    required_columns = %i[
      user_id order_number fulfillment_type subtotal exchange_discount
      delivery_charge total_amount payment_method payment_status order_status
    ]

    required_columns.each do |column|
      result = assert_database_violation(
        ActiveRecord::NotNullViolation,
        PG::NotNullViolation,
        column => nil
      )

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database enforces user address and service area foreign keys" do
    { user_id: User, address_id: Address, service_area_id: ServiceArea }.each do |column, parent|
      missing_id = parent.maximum(:id).to_i + 1
      foreign_key = Order.with_connection do |connection|
        connection.foreign_keys(:orders).find do |key|
          key.column == column.to_s && key.to_table == parent.table_name
        end
      end
      assert foreign_key, "Expected #{column} to reference #{parent.table_name}"

      result = assert_database_violation(
        ActiveRecord::InvalidForeignKey,
        PG::ForeignKeyViolation,
        column => missing_id
      )

      assert_equal foreign_key.name, constraint_name(result)
    end
  end

  test "database permits null address and service area references" do
    Order.insert!(database_row(address_id: nil, service_area_id: nil))
    order = Order.find_by!(order_number: @last_database_order_number)

    assert_nil order.address_id
    assert_nil order.service_area_id
  end

  test "monetary columns have precision twelve and scale two" do
    columns = Order.with_connection { |connection| connection.columns(:orders).index_by(&:name) }

    %w[subtotal exchange_discount delivery_charge total_amount].each do |name|
      column = columns.fetch(name)

      assert_equal :decimal, column.type
      assert_equal 12, column.precision
      assert_equal 2, column.scale
    end
  end

  test "delivery address database column is PostgreSQL jsonb" do
    column = Order.with_connection do |connection|
      connection.columns(:orders).find { |candidate| candidate.name == "delivery_address" }
    end

    assert_equal :jsonb, column&.type
    assert_equal "jsonb", column.sql_type
  end

  test "database independently supplies monetary and status defaults" do
    row = database_row.except(:exchange_discount, :delivery_charge, :payment_status, :order_status)
    Order.insert!(row)
    order = Order.find_by!(order_number: @last_database_order_number)

    assert_equal BigDecimal("0"), order.exchange_discount
    assert_equal BigDecimal("0"), order.delivery_charge
    assert_equal "pending", order.payment_status
    assert_equal "pending", order.order_status
  end

  private

  def create_user
    suffix = SecureRandom.hex(8)
    User.create!(phone: "8#{suffix.hex.to_s.last(9).rjust(9, "0")}")
  end

  def create_address(user)
    suffix = SecureRandom.hex(4)
    Address.create!(
      user: user,
      full_name: "Order Customer #{suffix}",
      phone: user.phone,
      address_line_1: "12 Battery Road",
      city: "Bengaluru",
      state: "Karnataka",
      pincode: "560001",
      address_type: :home
    )
  end

  def valid_order_attributes
    {
      user: @user,
      address: @address,
      service_area: @service_area,
      order_number: "ORD-#{SecureRandom.hex(8)}",
      fulfillment_type: :delivery,
      subtotal: BigDecimal("100.00"),
      exchange_discount: BigDecimal("10.00"),
      delivery_charge: BigDecimal("5.00"),
      total_amount: BigDecimal("95.00"),
      payment_method: :cod
    }
  end

  def build_order(attributes = {})
    Order.new(valid_order_attributes.merge(attributes))
  end

  def create_order(attributes = {})
    build_order(attributes).tap(&:save!)
  end

  def build_pickup_order(attributes = {})
    build_order({ fulfillment_type: :pickup, delivery_charge: 0, total_amount: 90 }.merge(attributes))
  end

  def create_pickup_order(attributes = {})
    build_pickup_order(attributes).tap(&:save!)
  end

  def assert_each_invalid_monetary_value(value)
    %i[subtotal exchange_discount delivery_charge total_amount].each do |attribute|
      order = build_order(attribute => value)

      assert_not order.valid?, "Expected #{attribute} to reject #{value.inspect}"
      assert_predicate order.errors[attribute], :present?, "Expected an error on #{attribute}"
    end
  end

  def delivery_snapshot
    {
      "full_name" => @address.full_name,
      "address_line_1" => @address.address_line_1,
      "city" => @address.city,
      "state" => @address.state,
      "pincode" => @address.pincode
    }
  end

  def database_row(**attributes)
    @last_database_order_number = "DB-ORD-#{SecureRandom.hex(8)}"
    {
      user_id: @user.id,
      address_id: @address.id,
      service_area_id: @service_area.id,
      order_number: @last_database_order_number,
      fulfillment_type: "delivery",
      subtotal: BigDecimal("100.00"),
      exchange_discount: BigDecimal("10.00"),
      delivery_charge: BigDecimal("5.00"),
      total_amount: BigDecimal("95.00"),
      payment_method: "cod",
      payment_status: "pending",
      order_status: "pending"
    }.merge(attributes)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = database_row(**attributes)

    error = assert_raises(rails_class) do
      Order.transaction(requires_new: true) { Order.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "orders", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
