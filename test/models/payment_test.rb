require "test_helper"

class PaymentTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  PAYMENT_METHODS = %w[cod online].freeze
  STATUSES = %w[pending paid failed partially_refunded refunded].freeze
  REQUIRED_COLUMNS = %w[payment_method amount refunded_amount status].freeze

  setup do
    suffix = SecureRandom.hex(8)
    @customer = User.create!(phone: "7#{suffix.hex.to_s.last(9).rjust(9, "0")}")
    @address = create_address(@customer)
    @service_area = ServiceArea.create!(
      area_name: "Payment Area #{suffix}", city: "Bengaluru", pincode: "560001"
    )
    @order = create_order
    @service_type = ServiceType.create!(
      name: "Payment Service #{suffix}", base_price: 25, duration_minutes: 30
    )
    @requested_slot = ServiceSlot.create!(
      starts_at: reference_time, ends_at: reference_time + 1.hour, max_bookings: 2
    )
    @service_booking = create_service_booking
  end

  # Associations and exactly one parent

  test "forward parent associations are optional belongs to associations" do
    { order: Order, service_booking: ServiceBooking }.each do |name, model|
      association = Payment.reflect_on_association(name)

      assert_equal :belongs_to, association&.macro
      assert_equal model, association.klass
      assert_equal true, association.options[:optional]
    end
  end

  test "valid order and service booking payments persist with the unused parent absent" do
    order_payment = create_payment
    booking_payment = create_payment(order: nil, service_booking: @service_booking)

    assert_equal @order, order_payment.reload.order
    assert_nil order_payment.service_booking
    assert_equal @service_booking, booking_payment.reload.service_booking
    assert_nil booking_payment.order
  end

  test "reverse payment associations restrict parent destruction" do
    { Order => :order, ServiceBooking => :service_booking }.each do |model, name|
      association = model.reflect_on_association(:payments)

      assert_equal :has_many, association&.macro
      assert_equal Payment, association.klass
      assert_equal name.to_s + "_id", association.foreign_key
      assert_equal :restrict_with_error, association.options[:dependent]
    end
  end

  test "reverse associations remain independent and allow multiple attempts" do
    first_order = create_payment(status: :failed)
    second_order = create_payment(status: :paid)
    first_booking = create_payment(order: nil, service_booking: @service_booking, status: :failed)
    second_booking = create_payment(order: nil, service_booking: @service_booking, status: :pending)

    assert_equal [ first_order.id, second_order.id ].sort, @order.reload.payments.ids.sort
    assert_equal [ first_booking.id, second_booking.id ].sort, @service_booking.reload.payments.ids.sort
    assert_empty @order.payments.where(service_booking_id: @service_booking.id)
    assert_empty @service_booking.payments.where(order_id: @order.id)
  end

  test "exactly one associated parent is accepted" do
    assert_predicate build_payment, :valid?
    assert_predicate build_payment(order: nil, service_booking: @service_booking), :valid?
  end

  test "both associated parents are rejected with a base error" do
    payment = build_payment(service_booking: @service_booking)

    assert_not payment.valid?
    assert_includes payment.errors[:base], "must belong to exactly one order or service booking"
  end

  test "no associated parent is rejected with a base error" do
    payment = build_payment(order: nil)

    assert_not payment.valid?
    assert_includes payment.errors[:base], "must belong to exactly one order or service booking"
  end

  test "nonexistent parent ids and invalid association inputs do not persist or raise validation errors" do
    missing_id = [ Order.maximum(:id), ServiceBooking.maximum(:id) ].compact.max.to_i + 1
    nonexistent_payments = [
      build_payment(order: nil, order_id: missing_id),
      build_payment(order: nil, service_booking_id: missing_id)
    ]

    nonexistent_payments.each do |payment|
      assert_nothing_raised { payment.valid? }
      assert_not payment.save
      assert_predicate payment.errors[:base], :present?
    end

    unsaved_parent_payment = build_payment(order: nil, service_booking: ServiceBooking.new)
    assert_nothing_raised { unsaved_parent_payment.valid? }
    assert_predicate unsaved_parent_payment, :valid?

    error = assert_raises(ActiveRecord::CheckViolation) do
      Payment.transaction(requires_new: true) { unsaved_parent_payment.save! }
    end

    assert_instance_of PG::CheckViolation, error.cause
    assert_equal "payments_exactly_one_parent_check", constraint_name(error.cause.result)
    assert_not_predicate unsaved_parent_payment, :persisted?
  end

  # Enums

  test "payment method uses the exact string backed mapping" do
    assert_equal PAYMENT_METHODS.index_with(&:itself), Payment.payment_methods
  end

  test "supported payment methods validate persist reload and expose prefixed predicates" do
    PAYMENT_METHODS.each do |method|
      payment = create_payment(payment_method: method).reload

      assert_equal method, payment.payment_method
      PAYMENT_METHODS.each do |candidate|
        assert_equal method == candidate, payment.public_send("payment_method_#{candidate}?")
      end
    end
  end

  test "unsupported nil and blank payment methods are rejected with attribute errors" do
    [ "cash", nil, "", "   " ].each do |value|
      assert_invalid_attribute :payment_method, value, :inclusion
    end
  end

  test "prefixed payment method scopes return persisted matching records" do
    payments = PAYMENT_METHODS.index_with { |method| create_payment(payment_method: method) }
    scope = Payment.where(id: payments.values.map(&:id))

    PAYMENT_METHODS.each do |method|
      assert_equal [ payments.fetch(method).id ], scope.public_send("payment_method_#{method}").ids
    end
  end

  test "status uses the exact string backed mapping and defaults to pending" do
    assert_equal STATUSES.index_with(&:itself), Payment.statuses
    assert_equal "pending", Payment.new.status
  end

  test "all supported statuses validate persist reload and expose prefixed predicates" do
    payments = STATUSES.index_with { |status| create_payment(status: status).reload }

    payments.each do |status, payment|
      assert_equal status, payment.status
      STATUSES.each do |candidate|
        assert_equal status == candidate, payment.public_send("status_#{candidate}?")
      end
    end
  end

  test "unsupported nil and blank statuses are rejected with attribute errors" do
    [ "authorized", nil, "", "   " ].each do |value|
      assert_invalid_attribute :status, value, :inclusion
    end
  end

  test "prefixed status scopes return persisted matching records" do
    payments = STATUSES.index_with { |status| create_payment(status: status) }
    scope = Payment.where(id: payments.values.map(&:id))

    STATUSES.each do |status|
      assert_equal [ payments.fetch(status).id ], scope.public_send("status_#{status}").ids
    end
  end

  # Monetary values and refund limit

  test "amount and refunded amount independently accept zero positive integers and decimals" do
    %i[amount refunded_amount].each do |attribute|
      [ 0, 10, BigDecimal("10.25") ].each do |value|
        attributes = { amount: BigDecimal("20.00"), refunded_amount: 0, attribute => value }
        attributes[:amount] = BigDecimal("20.00") if attribute == :refunded_amount && value > 20

        assert_predicate build_payment(**attributes), :valid?
      end
    end
  end

  test "amount and refunded amount independently reject negative nil and nonnumeric inputs" do
    %i[amount refunded_amount].each do |attribute|
      [ BigDecimal("-0.01"), nil, "not-a-number" ].each do |value|
        payment = build_payment(attribute => value)

        assert_nothing_raised { payment.valid? }
        assert_not payment.valid?
        assert_predicate payment.errors[attribute], :present?
      end
    end
  end

  test "amount and refunded amount independently reject NaN and infinities without raising" do
    %i[amount refunded_amount].each do |attribute|
      %w[NaN Infinity -Infinity].each do |value|
        payment = build_payment(attribute => BigDecimal(value))

        assert_nothing_raised { payment.valid? }
        assert_not payment.valid?
        assert_includes payment.errors[attribute], "must be a finite number"
      end
    end
  end

  test "decimal monetary values persist at scale and refunded amount defaults to zero" do
    payment = create_payment(amount: BigDecimal("123.456"))
    defaulted = Payment.new

    assert_equal BigDecimal("123.46"), payment.reload.amount
    assert_instance_of BigDecimal, payment.amount
    assert_equal BigDecimal("0"), defaulted.refunded_amount
  end

  test "refund limit accepts zero partial equal and zero payment refunds" do
    [
      [ "10.00", "0" ], [ "10.00", "4.25" ], [ "10.00", "10.00" ], [ "0", "0" ]
    ].each do |amount, refund|
      assert_predicate build_payment(amount: BigDecimal(amount), refunded_amount: BigDecimal(refund)), :valid?
    end
  end

  test "refund above amount is rejected including a positive refund on zero payment" do
    [ [ "10.00", "10.01" ], [ "0", "0.01" ] ].each do |amount, refund|
      payment = build_payment(amount: BigDecimal(amount), refunded_amount: BigDecimal(refund))

      assert_not payment.valid?
      assert_includes payment.errors[:refunded_amount], "cannot exceed amount"
    end
  end

  test "refund limit validation safely ignores missing negative and nonfinite operands" do
    [
      [ nil, 0 ], [ 10, nil ], [ -1, 0 ], [ 10, -1 ],
      [ BigDecimal("NaN"), 0 ], [ 10, BigDecimal("Infinity") ],
      [ BigDecimal("-Infinity"), 0 ]
    ].each do |amount, refund|
      payment = build_payment(amount: amount, refunded_amount: refund)

      assert_nothing_raised { payment.valid? }
      assert_not payment.valid?
    end
  end

  # Optional details and helpers

  test "all gateway details and paid at are independently optional for both payment methods" do
    %i[cod online].each do |method|
      payment = create_payment(
        payment_method: method, payment_gateway: nil, gateway_order_id: nil,
        transaction_id: nil, paid_at: nil
      ).reload

      assert_nil payment.payment_gateway
      assert_nil payment.gateway_order_id
      assert_nil payment.transaction_id
      assert_nil payment.paid_at
    end
  end

  test "gateway details and paid at persist and gateway identifiers need not be unique" do
    paid_at = Time.zone.local(2026, 2, 3, 12, 34, 56)
    first = create_payment(
      payment_method: :online, payment_gateway: "sample-gateway",
      gateway_order_id: "gateway-order-1", transaction_id: "transaction-1", paid_at: paid_at
    ).reload
    second = create_payment(gateway_order_id: first.gateway_order_id, transaction_id: first.transaction_id)

    assert_equal "sample-gateway", first.payment_gateway
    assert_equal "gateway-order-1", first.gateway_order_id
    assert_equal "transaction-1", first.transaction_id
    assert_equal paid_at, first.paid_at
    assert_predicate second, :persisted?
  end

  test "parent type helper methods reflect the associated parent" do
    order_payment = build_payment
    booking_payment = build_payment(order: nil, service_booking: @service_booking)

    assert_predicate order_payment, :order_payment?
    assert_not order_payment.service_booking_payment?
    assert_not booking_payment.order_payment?
    assert_predicate booking_payment, :service_booking_payment?
  end

  test "net amount uses exact decimal arithmetic for valid operands" do
    {
      [ "10.00", "0" ] => "10.00",
      [ "10.25", "4.10" ] => "6.15",
      [ "10.25", "10.25" ] => "0",
      [ "0", "0" ] => "0"
    }.each do |(amount, refund), expected|
      payment = build_payment(amount: BigDecimal(amount), refunded_amount: BigDecimal(refund))

      assert_instance_of BigDecimal, payment.net_amount
      assert_equal BigDecimal(expected), payment.net_amount
    end
  end

  test "net amount returns nil for missing negative and nonfinite values" do
    invalid_monetary_pairs.each do |amount, refund|
      assert_nil build_payment(amount: amount, refunded_amount: refund).net_amount
    end
  end

  test "net amount can be negative for an invalid over refunded record" do
    payment = build_payment(amount: BigDecimal("10"), refunded_amount: BigDecimal("11"))

    assert_equal BigDecimal("-1"), payment.net_amount
    assert_not payment.valid?
  end

  test "amount based partial and full refund helpers cover their boundaries" do
    scenarios = [
      [ "10", "4", true, false ], [ "10", "0", false, false ],
      [ "10", "10", false, true ], [ "10", "11", false, false ],
      [ "0", "0", false, false ]
    ]

    scenarios.each do |amount, refund, partial, full|
      payment = build_payment(amount: BigDecimal(amount), refunded_amount: BigDecimal(refund))

      assert_equal partial, payment.partially_refunded?
      assert_equal full, payment.fully_refunded?
    end
  end

  test "amount based refund helpers reject missing negative and nonfinite operands" do
    invalid_monetary_pairs.each do |amount, refund|
      payment = build_payment(amount: amount, refunded_amount: refund)

      assert_not payment.partially_refunded?
      assert_not payment.fully_refunded?
    end
  end

  test "enum refund status predicates remain independent from amount based helpers" do
    status_partial_without_refund = build_payment(status: :partially_refunded, refunded_amount: 0)
    monetary_partial_with_pending_status = build_payment(status: :pending, refunded_amount: 2)
    status_refunded_without_refund = build_payment(status: :refunded, refunded_amount: 0)
    monetary_full_with_paid_status = build_payment(status: :paid, refunded_amount: 10)

    assert_predicate status_partial_without_refund, :status_partially_refunded?
    assert_not status_partial_without_refund.partially_refunded?
    assert_not monetary_partial_with_pending_status.status_partially_refunded?
    assert_predicate monetary_partial_with_pending_status, :partially_refunded?
    assert_predicate status_refunded_without_refund, :status_refunded?
    assert_not status_refunded_without_refund.fully_refunded?
    assert_not monetary_full_with_paid_status.status_refunded?
    assert_predicate monetary_full_with_paid_status, :fully_refunded?
  end

  # Scopes, attempts, deletion, and parent isolation

  test "parent scopes include only their respective payment type" do
    order_payment = create_payment
    booking_payment = create_payment(order: nil, service_booking: @service_booking)
    scope = Payment.where(id: [ order_payment.id, booking_payment.id ])

    assert_equal [ order_payment.id ], scope.for_orders.ids
    assert_equal [ booking_payment.id ], scope.for_service_bookings.ids
  end

  test "recent orders by distinct created at values rather than insertion order" do
    middle = create_payment(created_at: reference_time + 1.hour)
    newest = create_payment(created_at: reference_time + 2.hours)
    oldest = create_payment(created_at: reference_time)
    scope = Payment.where(id: [ middle.id, newest.id, oldest.id ])

    assert_equal [ newest.id, middle.id, oldest.id ], scope.recent.ids
  end

  test "custom and enum scopes chain for both parent types" do
    paid_order = create_payment(status: :paid, created_at: reference_time + 1.hour)
    failed_order = create_payment(status: :failed, created_at: reference_time + 2.hours)
    pending_booking = create_payment(order: nil, service_booking: @service_booking, status: :pending)
    paid_booking = create_payment(order: nil, service_booking: @service_booking, status: :paid)
    scope = Payment.where(id: [ paid_order.id, failed_order.id, pending_booking.id, paid_booking.id ])

    assert_equal [ paid_order.id ], scope.for_orders.status_paid.recent.ids
    assert_equal [ pending_booking.id ], scope.for_service_bookings.status_pending.ids
  end

  test "multiple order attempts retain independent failed successful amounts and statuses" do
    first_failed = create_payment(status: :failed, amount: BigDecimal("10.00"))
    second_failed = create_payment(status: :failed, amount: BigDecimal("11.25"))
    successful = create_payment(status: :paid, amount: BigDecimal("12.50"))

    assert_equal 3, @order.payments.count
    assert_equal [ "failed", "failed", "paid" ], @order.payments.order(:id).pluck(:status)
    assert_equal [ BigDecimal("10.00"), BigDecimal("11.25"), BigDecimal("12.50") ],
      @order.payments.order(:id).pluck(:amount)
    assert_predicate first_failed.reload, :status_failed?
    assert_predicate second_failed.reload, :status_failed?
    assert_predicate successful.reload, :status_paid?
  end

  test "multiple service booking attempts remain independent without overwriting" do
    first = create_payment(order: nil, service_booking: @service_booking, status: :failed, amount: 8)
    second = create_payment(order: nil, service_booking: @service_booking, status: :pending, amount: 9)

    assert_equal 2, @service_booking.payments.count
    assert_equal [ first.id, second.id ], @service_booking.payments.order(:id).ids
    assert_equal [ BigDecimal("8"), BigDecimal("9") ], @service_booking.payments.order(:id).pluck(:amount)
  end

  test "order destruction is restricted solely by its payment and preserves both records" do
    order = create_order(address: nil, service_area: nil)
    payment = create_payment(order: order)

    assert_empty order.order_items
    assert_not order.destroy
    assert order.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "payments")
    assert Order.exists?(order.id)
    assert Payment.exists?(payment.id)
  end

  test "service booking destruction is restricted by its payment and preserves both records" do
    booking = create_service_booking(service_slot: nil, address: nil, confirmed_by: nil)
    payment = create_payment(order: nil, service_booking: booking)

    assert_not booking.destroy
    assert booking.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "payments")
    assert ServiceBooking.exists?(booking.id)
    assert Payment.exists?(payment.id)
  end

  test "creating and updating a payment does not synchronize order payment state or totals" do
    original = @order.slice(:payment_status, :subtotal, :exchange_discount, :delivery_charge, :total_amount)
    payment = create_payment(status: :pending)
    payment.update!(status: :paid, refunded_amount: BigDecimal("2.00"))

    assert_equal original, @order.reload.slice(*original.keys)
    assert_predicate @order, :valid?
  end

  test "creating and updating a payment does not synchronize booking payment state or totals" do
    @service_booking.update!(estimated_price: 10, final_price: 12)
    original = @service_booking.slice(:payment_status, :estimated_price, :final_price)
    payment = create_payment(order: nil, service_booking: @service_booking, status: :pending)
    payment.update!(status: :paid, refunded_amount: BigDecimal("2.00"))

    assert_equal original, @service_booking.reload.slice(*original.keys)
    assert_predicate @service_booking, :valid?
  end

  # PostgreSQL constraints and schema

  test "database exactly one parent constraint rejects zero or two parents and accepts either one" do
    [
      { order_id: nil, service_booking_id: nil },
      { order_id: @order.id, service_booking_id: @service_booking.id }
    ].each do |attributes|
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, **attributes)

      assert_equal "payments_exactly_one_parent_check", constraint_name(result)
    end

    order_result = Payment.insert!(database_row, returning: %w[order_id service_booking_id])
    booking_result = Payment.insert!(
      database_row(order_id: nil, service_booking_id: @service_booking.id),
      returning: %w[order_id service_booking_id]
    )

    assert_equal [ [ @order.id, nil ] ], order_result.rows
    assert_equal [ [ nil, @service_booking.id ] ], booking_result.rows
  end

  test "database monetary constraints reject negative and over refunded rows with actual named checks" do
    negative_amount = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation,
      amount: BigDecimal("-1"), refunded_amount: BigDecimal("-1")
    )
    negative_refund = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation, refunded_amount: BigDecimal("-0.01")
    )
    excessive_refund = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation, amount: 1, refunded_amount: 2
    )

    assert_includes %w[payments_amount_check payments_refunded_amount_check], constraint_name(negative_amount)
    assert_equal "payments_refunded_amount_check", constraint_name(negative_refund)
    assert_equal "payments_refund_limit_check", constraint_name(excessive_refund)
  end

  test "database monetary constraints accept zero partial and full refunds" do
    rows = [ [ 0, 0 ], [ 10, BigDecimal("4.25") ], [ 10, 10 ] ].map do |amount, refund|
      database_row(amount: amount, refunded_amount: refund)
    end

    assert_difference("Payment.count", 3) { Payment.insert_all!(rows) }
  end

  test "database metadata contains all exact payment check definitions" do
    checks = Payment.with_connection do |connection|
      connection.check_constraints(:payments).index_by(&:name).transform_values(&:expression)
    end

    assert_match(/num_nonnulls\(order_id, service_booking_id\) = 1/, checks.fetch("payments_exactly_one_parent_check"))
    assert_match(/amount >= 0/, checks.fetch("payments_amount_check"))
    assert_match(/refunded_amount >= 0/, checks.fetch("payments_refunded_amount_check"))
    assert_match(/refunded_amount <= amount/, checks.fetch("payments_refund_limit_check"))
  end

  test "database rejects nulls in every required payment column" do
    REQUIRED_COLUMNS.each do |column|
      result = assert_database_violation(
        ActiveRecord::NotNullViolation, PG::NotNullViolation, column.to_sym => nil
      )

      assert_equal column, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database enforces both parent foreign keys for nonexistent ids" do
    { order_id: Order, service_booking_id: ServiceBooking }.each do |column, model|
      foreign_key = Payment.with_connection do |connection|
        connection.foreign_keys(:payments).find do |key|
          key.column == column.to_s && key.to_table == model.table_name
        end
      end
      missing_id = model.maximum(:id).to_i + 1
      attributes = { order_id: nil, service_booking_id: nil, column => missing_id }
      result = assert_database_violation(
        ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, **attributes
      )

      assert foreign_key
      assert_equal foreign_key.name, constraint_name(result)
    end
  end

  test "database columns have exact types nullability precision scale and standard fields" do
    Payment.with_connection do |connection|
      columns = connection.columns(:payments).index_by(&:name)
      expected_types = {
        "id" => :integer, "order_id" => :integer, "service_booking_id" => :integer,
        "payment_method" => :string, "payment_gateway" => :string,
        "gateway_order_id" => :string, "transaction_id" => :string,
        "amount" => :decimal, "refunded_amount" => :decimal, "status" => :string,
        "paid_at" => :datetime, "created_at" => :datetime, "updated_at" => :datetime
      }

      assert_equal expected_types, columns.transform_values(&:type)
      assert_equal %w[order_id service_booking_id payment_gateway gateway_order_id transaction_id paid_at].sort,
        columns.values.select(&:null).map(&:name).sort
      assert_equal "id", connection.primary_key(:payments)
      %w[id order_id service_booking_id].each do |name|
        assert_equal "bigint", columns.fetch(name).sql_type
      end
      %w[amount refunded_amount].each do |name|
        column = columns.fetch(name)
        assert_equal [ 12, 2 ], [ column.precision, column.scale ]
      end
    end
  end

  test "database has all required nonunique single column indexes" do
    indexes = Payment.with_connection { |connection| connection.indexes(:payments).index_by(&:name) }

    %w[order_id service_booking_id gateway_order_id transaction_id status].each do |column|
      index = indexes.fetch("index_payments_on_#{column}")

      assert_equal [ column ], index.columns
      assert_not index.unique
      assert_nil index.where
    end
  end

  test "database independently supplies refund and status defaults when omitted" do
    result = Payment.insert!(
      database_row.except(:refunded_amount, :status), returning: %w[refunded_amount status]
    )

    assert_equal [ [ BigDecimal("0"), "pending" ] ], result.rows
  end

  private

  def reference_time
    Time.zone.local(2026, 1, 15, 10)
  end

  def create_address(user)
    Address.create!(
      user: user, full_name: "Payment Customer", phone: user.phone,
      address_line_1: "12 Battery Road", city: "Bengaluru", state: "Karnataka",
      pincode: "560001", address_type: :home
    )
  end

  def create_order(**attributes)
    Order.create!(
      {
        user: @customer, address: @address, service_area: @service_area,
        order_number: "PAY-ORD-#{SecureRandom.hex(8)}", fulfillment_type: :delivery,
        subtotal: BigDecimal("100.00"), exchange_discount: BigDecimal("10.00"),
        delivery_charge: BigDecimal("5.00"), total_amount: BigDecimal("95.00"),
        payment_method: :cod
      }.merge(attributes)
    )
  end

  def create_service_booking(**attributes)
    ServiceBooking.create!(
      {
        user: @customer, service_type: @service_type, service_area: @service_area,
        requested_slot: @requested_slot, booking_number: "PAY-BOOK-#{SecureRandom.hex(8)}",
        service_address: { "line" => "12 Battery Road", "city" => "Bengaluru" }
      }.merge(attributes)
    )
  end

  def build_payment(**attributes)
    Payment.new(
      { order: @order, payment_method: :cod, amount: BigDecimal("10.00") }.merge(attributes)
    )
  end

  def create_payment(**attributes)
    build_payment(**attributes).tap(&:save!)
  end

  def assert_invalid_attribute(attribute, value, error)
    payment = build_payment(attribute => value)

    assert_nothing_raised { payment.valid? }
    assert_not payment.valid?
    assert payment.errors.of_kind?(attribute, error),
      "Expected #{attribute}=#{value.inspect} to have #{error.inspect}; got #{payment.errors.to_hash}"
  end

  def invalid_monetary_pairs
    [
      [ nil, 0 ], [ 10, nil ], [ -1, 0 ], [ 10, -1 ],
      [ BigDecimal("NaN"), 0 ], [ 10, BigDecimal("Infinity") ],
      [ BigDecimal("-Infinity"), 0 ]
    ]
  end

  def database_row(**attributes)
    {
      order_id: @order.id, service_booking_id: nil, payment_method: "cod",
      amount: BigDecimal("10.00"), refunded_amount: BigDecimal("0"), status: "pending"
    }.merge(attributes)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    error = assert_raises(rails_class) do
      Payment.transaction(requires_new: true) { Payment.insert!(database_row(**attributes)) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "payments", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
