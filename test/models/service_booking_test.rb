require "test_helper"

class ServiceBookingTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  REFERENCES = {
    user_id: User, service_type_id: ServiceType, service_area_id: ServiceArea,
    requested_slot_id: ServiceSlot, service_slot_id: ServiceSlot, address_id: Address, confirmed_by_id: User
  }.freeze

  REQUIRED_COLUMNS = %w[
    user_id service_type_id service_area_id requested_slot_id booking_number service_address payment_status booking_status
  ].freeze

  OPTIONAL_DETAILS = {
    vehicle_type: "Car", vehicle_model: "Sample vehicle", battery_details: "12 V battery",
    customer_notes: "Call on arrival", admin_notes: "Bring a tester",
    rejection_reason: "Outside requested window", reschedule_reason: "Customer requested a later slot"
  }.freeze

  setup do
    @customer = User.create!(phone: "9876543210")
    @confirmer = User.create!(phone: "9876543211")
    @service_type = ServiceType.create!(name: "Sample battery inspection", base_price: 25, duration_minutes: 30)
    @service_area = ServiceArea.create!(area_name: "Sample Area", city: "Bengaluru", pincode: "560001")
    @requested_slot = create_slot(reference_time)
    @confirmed_slot = create_slot(reference_time + 2.hours)
    @address = create_address(@customer)
  end

  test "all seven forward associations have the expected targets keys and optional settings" do
    {
      user: [ User, "user_id", false, nil ],
      service_type: [ ServiceType, "service_type_id", false, nil ],
      service_area: [ ServiceArea, "service_area_id", false, nil ],
      requested_slot: [ ServiceSlot, "requested_slot_id", false, :requested_service_bookings ],
      service_slot: [ ServiceSlot, "service_slot_id", true, nil ],
      address: [ Address, "address_id", true, nil ],
      confirmed_by: [ User, "confirmed_by_id", true, :confirmed_service_bookings ]
    }.each do |name, (model, key, optional, inverse)|
      association = ServiceBooking.reflect_on_association(name)

      assert_equal :belongs_to, association&.macro
      assert_equal model, association.klass
      assert_equal key, association.foreign_key
      assert_equal optional, association.options.fetch(:optional, false)
      assert_equal inverse, association.inverse_of&.name if inverse
    end
  end

  %i[user service_type service_area requested_slot].each do |name|
    test "#{name} is independently required" do
      assert_invalid_attribute name, nil, :blank
    end
  end

  %i[service_slot address confirmed_by].each do |name|
    test "#{name} can independently be nil" do
      assert_nil create_booking(name => nil).reload.public_send(name)
    end
  end

  test "a pending booking can be persisted with all three optional associations absent" do
    booking = create_booking(service_slot: nil, address: nil, confirmed_by: nil).reload

    assert_predicate booking, :booking_status_pending?
    assert_equal [ nil, nil, nil ], [ booking.service_slot_id, booking.address_id, booking.confirmed_by_id ]
  end

  test "all seven reverse associations have the expected keys and deletion policies" do
    [
      [ User, :service_bookings, "user_id", :restrict_with_error, nil ],
      [ User, :confirmed_service_bookings, "confirmed_by_id", :restrict_with_error, :confirmed_by ],
      [ ServiceType, :service_bookings, "service_type_id", :restrict_with_error, nil ],
      [ ServiceArea, :service_bookings, "service_area_id", :restrict_with_error, nil ],
      [ ServiceSlot, :requested_service_bookings, "requested_slot_id", :restrict_with_error, :requested_slot ],
      [ ServiceSlot, :service_bookings, "service_slot_id", :restrict_with_error, nil ],
      [ Address, :service_bookings, "address_id", :nullify, nil ]
    ].each do |model, name, key, dependent, inverse|
      association = model.reflect_on_association(name)

      assert_equal :has_many, association&.macro
      assert_equal ServiceBooking, association.klass
      assert_equal key, association.foreign_key
      assert_equal dependent, association.options[:dependent]
      assert_equal inverse, association.inverse_of&.name if inverse
    end
  end

  test "persisted forward and reverse associations distinguish requested and confirmed roles" do
    booking = create_booking.reload
    other = create_booking(
      user: @confirmer, confirmed_by: @customer, address: nil,
      requested_slot: @confirmed_slot, service_slot: @requested_slot
    )

    assert_equal @customer, booking.user
    assert_equal @service_type, booking.service_type
    assert_equal @service_area, booking.service_area
    assert_equal @requested_slot, booking.requested_slot
    assert_equal @confirmed_slot, booking.service_slot
    assert_equal @address, booking.address
    assert_equal @confirmer, booking.confirmed_by

    assert_equal [ booking.id ], @customer.service_bookings.ids
    assert_equal [ other.id ], @customer.confirmed_service_bookings.ids
    assert_equal [ other.id ], @confirmer.service_bookings.ids
    assert_equal [ booking.id ], @confirmer.confirmed_service_bookings.ids
    assert_equal [ booking.id, other.id ].sort, @service_type.service_bookings.ids.sort
    assert_equal [ booking.id, other.id ].sort, @service_area.service_bookings.ids.sort
    assert_equal [ booking.id ], @requested_slot.requested_service_bookings.ids
    assert_equal [ other.id ], @requested_slot.service_bookings.ids
    assert_equal [ other.id ], @confirmed_slot.requested_service_bookings.ids
    assert_equal [ booking.id ], @confirmed_slot.service_bookings.ids
    assert_equal [ booking.id ], @address.service_bookings.ids
  end

  test "distinct supplied booking numbers persist and can be retained across updates" do
    first = create_booking(booking_number: "SAMPLE-001")
    second = create_booking(booking_number: "SAMPLE-002")
    first.update!(customer_notes: "Changed notes")

    assert_equal "SAMPLE-001", first.reload.booking_number
    assert_equal "SAMPLE-002", second.reload.booking_number
  end

  test "booking number rejects nil empty whitespace and duplicate values" do
    [ nil, "", "   " ].each { |value| assert_invalid_attribute :booking_number, value, :blank }
    assert_invalid_attribute :booking_number, create_booking.booking_number, :taken
  end

  test "booking status uses the exact string mapping with persisted prefixed predicates and scopes" do
    statuses = %w[pending confirmed rescheduled in_progress completed rejected cancelled]
    assert_equal statuses.index_with(&:itself), ServiceBooking.booking_statuses

    bookings = statuses.index_with { |status| create_booking(booking_status: status).reload }
    scope = ServiceBooking.where(id: bookings.values.map(&:id))

    bookings.each do |status, expected|
      assert_equal status, expected.booking_status
      assert_equal [ expected.id ], scope.public_send("booking_status_#{status}").ids
      bookings.each_value do |booking|
        assert_equal expected == booking, booking.public_send("booking_status_#{status}?")
      end
    end
  end

  test "booking and payment status default to pending on new records" do
    booking = build_booking

    assert_equal "pending", booking.booking_status
    assert_equal "pending", booking.payment_status
  end

  test "booking status rejects unsupported nil and blank values" do
    [ "unsupported", nil, "", "   " ].each do |value|
      assert_invalid_attribute :booking_status, value, :inclusion
    end
  end

  test "payment status accepts nonblank values and rejects missing or blank values" do
    booking = create_booking(payment_status: "sample-payment-state")

    assert_equal "sample-payment-state", booking.reload.payment_status
    [ nil, "", "   " ].each { |value| assert_invalid_attribute :payment_status, value, :blank }
  end

  test "a nested JSON object persists with or without a saved address" do
    [ @address, nil ].each do |address|
      booking = create_booking(address: address)

      assert_equal service_address, booking.reload.service_address
    end
  end

  test "service address must be a nonempty object even without a saved address" do
    [ nil, {} ].each do |value|
      booking = build_booking(address: nil, service_address: value)

      assert_not booking.valid?
      assert booking.errors.of_kind?(:service_address, :blank)
    end

    [ "not an object", "{}", [ "line" ], 42, true, false ].each do |value|
      assert_invalid_attribute :service_address, value, "must be a JSON object"
    end
  end

  test "a saved address must belong to the customer" do
    assert_predicate build_booking(address: @address), :valid?
    assert_invalid_attribute :address, create_address(@confirmer), "must belong to the booking user"
  end

  test "saved address edits do not rewrite the booking snapshot" do
    booking = create_booking
    @address.update!(address_line_1: "99 Updated Road")

    assert_equal service_address, booking.reload.service_address
  end

  %i[estimated_price final_price].each do |attribute|
    test "#{attribute} persists nil zero and positive integer and decimal amounts" do
      [ nil, 0, 12, BigDecimal("12.34") ].each do |value|
        actual = create_booking(attribute => value).reload.public_send(attribute)

        if value.nil?
          assert_nil actual
        else
          assert_instance_of BigDecimal, actual
          assert_equal BigDecimal(value.to_s), actual
        end
      end
    end

    test "#{attribute} rejects negative nonnumeric and nonfinite inputs without raising" do
      assert_invalid_attribute attribute, BigDecimal("-0.01"), :greater_than_or_equal_to
      assert_invalid_attribute attribute, "not-a-number", :not_a_number
      %w[NaN Infinity -Infinity].each do |value|
        assert_invalid_attribute attribute, BigDecimal(value), "must be a finite number"
      end
    end

    test "#{attribute} availability includes zero and positive amounts" do
      helper = "#{attribute}_available?"

      assert_equal true, build_booking(attribute => 0).public_send(helper)
      assert_equal true, build_booking(attribute => 10).public_send(helper)
      assert_equal false, build_booking(attribute => nil).public_send(helper)
    end
  end

  test "historical confirmation and completion times may be absent independent equal or ordered" do
    time = reference_time
    [
      [ nil, nil ], [ time, nil ], [ nil, time ], [ time, time ], [ time, time + 1.hour ]
    ].each do |confirmed_at, completed_at|
      booking = create_booking(confirmed_at: confirmed_at, completed_at: completed_at).reload

      assert_equal [ confirmed_at, completed_at ], [ booking.confirmed_at, booking.completed_at ]
    end
  end

  test "completion cannot precede confirmation" do
    booking = build_booking(confirmed_at: reference_time, completed_at: reference_time - 1.second)

    assert_not booking.valid?
    assert booking.errors.of_kind?(:completed_at, "cannot be before confirmed_at")
  end

  test "optional vehicle notes and reason fields accept nil and persist text" do
    empty = create_booking(**OPTIONAL_DETAILS.transform_values { nil })
    filled = create_booking(**OPTIONAL_DETAILS)

    assert_equal OPTIONAL_DETAILS.transform_values { nil }, empty.reload.slice(*OPTIONAL_DETAILS.keys).symbolize_keys
    assert_equal OPTIONAL_DETAILS, filled.reload.slice(*OPTIONAL_DETAILS.keys).symbolize_keys
  end

  test "requested and confirmed slots persist independently through assignment and rescheduled status" do
    booking = create_booking(service_slot: nil)
    assert_equal [ @requested_slot.id, nil ], slot_ids(booking)

    booking.update!(service_slot: @requested_slot)
    assert_equal [ @requested_slot.id, @requested_slot.id ], slot_ids(booking)

    booking.update!(service_slot: @confirmed_slot)
    assert_equal [ @requested_slot.id, @confirmed_slot.id ], slot_ids(booking)

    booking.update!(booking_status: :rescheduled)
    assert_equal [ @requested_slot.id, @confirmed_slot.id ], slot_ids(booking)
    assert_predicate booking, :booking_status_rescheduled?
  end

  test "confirmed slot assignment reflects the confirmed slot only" do
    assert_equal true, build_booking.confirmed_slot_assigned?
    assert_equal false, build_booking(service_slot: nil).confirmed_slot_assigned?
  end

  test "price difference preserves exact signed decimal values and handles missing prices" do
    [
      [ "10.01", "10.03", "0.02" ], [ "10.03", "10.01", "-0.02" ], [ "10.01", "10.01", "0" ],
      [ "0", "10.01", "10.01" ], [ "10.01", "0", "-10.01" ]
    ].each do |estimate, final, expected|
      difference = build_booking(estimated_price: BigDecimal(estimate), final_price: BigDecimal(final)).price_difference

      assert_instance_of BigDecimal, difference
      assert_equal BigDecimal(expected), difference
    end
    [ [ nil, 10 ], [ 10, nil ], [ nil, nil ] ].each do |estimate, final|
      assert_nil build_booking(estimated_price: estimate, final_price: final).price_difference
    end
  end

  test "recent sorts persisted bookings by descending creation time and composes with status scopes" do
    middle = create_booking(created_at: reference_time + 1.hour, booking_status: :confirmed)
    newest = create_booking(created_at: reference_time + 2.hours, booking_status: :pending)
    oldest = create_booking(created_at: reference_time, booking_status: :pending)
    scope = ServiceBooking.where(id: [ middle.id, newest.id, oldest.id ])

    assert_equal [ newest.id, middle.id, oldest.id ], scope.recent.ids
    assert_equal [ newest.id, oldest.id ], scope.booking_status_pending.recent.ids
  end

  test "customer destruction is restricted by their own service bookings" do
    # This customer has no saved addresses or other dependent records.
    customer = User.create!(phone: "9876543212")
    booking = create_booking(user: customer, address: nil)

    assert_restricted customer, "service bookings", booking, :user_id
  end

  test "confirming user destruction is restricted by their confirmed bookings" do
    booking = create_booking

    assert_empty @confirmer.service_bookings
    assert_restricted @confirmer, "confirmed service bookings", booking, :confirmed_by_id
  end

  test "service type destruction is restricted by service bookings" do
    assert_restricted @service_type, "service bookings", create_booking, :service_type_id
  end

  test "service area destruction is restricted by service bookings" do
    assert_empty @service_area.orders
    assert_restricted @service_area, "service bookings", create_booking, :service_area_id
  end

  test "requested slot destruction is restricted by requested bookings" do
    booking = create_booking

    assert_empty @requested_slot.service_bookings
    assert_restricted @requested_slot, "requested service bookings", booking, :requested_slot_id
  end

  test "confirmed slot destruction is restricted by confirmed slot bookings" do
    booking = create_booking

    assert_empty @confirmed_slot.requested_service_bookings
    assert_restricted @confirmed_slot, "service bookings", booking, :service_slot_id
  end

  test "address destruction nullifies the reference and preserves the snapshot and other booking data" do
    booking = create_booking(customer_notes: "Original notes", estimated_price: BigDecimal("12.34")).reload
    original = booking.attributes.except("address_id")

    @address.destroy!

    assert_not Address.exists?(@address.id)
    assert_nil booking.reload.address_id
    assert_equal service_address, booking.service_address
    assert_equal original, booking.attributes.except("address_id")
  end

  test "database rejects duplicate booking numbers and accepts distinct ones" do
    ServiceBooking.insert!(database_row(booking_number: "DB-001"))
    ServiceBooking.insert!(database_row(booking_number: "DB-002"))
    result = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation, booking_number: "DB-001")

    assert_equal "index_service_bookings_on_booking_number", constraint_name(result)
    assert_equal %w[DB-001 DB-002], ServiceBooking.where(booking_number: %w[DB-001 DB-002]).order(:booking_number).pluck(:booking_number)
  end

  %i[estimated_price final_price].each do |attribute|
    test "database enforces the named nonnegative #{attribute} check" do
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, attribute => BigDecimal("-0.01"))

      assert_equal "service_bookings_#{attribute}_check", constraint_name(result)
    end
  end

  test "database accepts nil zero and positive prices" do
    prices = [ [ nil, nil ], [ 0, BigDecimal("15.60") ], [ BigDecimal("17.25"), 0 ] ]
    rows = prices.map { |estimated, final| database_row(estimated_price: estimated, final_price: final) }
    ServiceBooking.insert_all!(rows)

    rows.each do |row|
      booking = ServiceBooking.find_by!(booking_number: row.fetch(:booking_number))
      assert_equal row.values_at(:estimated_price, :final_price), [ booking.estimated_price, booking.final_price ]
    end
  end

  test "database rejects nulls in all eight required business columns" do
    REQUIRED_COLUMNS.each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column.to_sym => nil)

      assert_equal column, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  REFERENCES.each do |column, parent|
    test "database enforces the #{column} foreign key" do
      foreign_key = ServiceBooking.with_connection do |connection|
        connection.foreign_keys(:service_bookings).find { |key| key.column == column.to_s && key.to_table == parent.table_name }
      end
      assert foreign_key, "Expected #{column} to reference #{parent.table_name}"

      result = assert_database_violation(
        ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, column => parent.maximum(:id) + 1
      )

      assert_equal foreign_key.name, constraint_name(result)
    end
  end

  test "database accepts absent optional foreign keys" do
    row = database_row.except(:service_slot_id, :address_id, :confirmed_by_id)
    result = ServiceBooking.insert!(row, returning: %w[service_slot_id address_id confirmed_by_id])

    assert_equal [ [ nil, nil, nil ] ], result.rows
  end

  test "database supplies pending for each omitted status independently" do
    rows = [
      database_row(payment_status: "sample-payment-state").except(:booking_status),
      database_row(booking_status: "confirmed").except(:payment_status)
    ]
    results = rows.map { |row| ServiceBooking.insert!(row, returning: %w[booking_status payment_status]).rows.fetch(0) }

    assert_equal [ [ "pending", "sample-payment-state" ], [ "confirmed", "pending" ] ], results
  end

  test "database has all approved column types nullability and decimal precision plus standard Rails fields" do
    ServiceBooking.with_connection do |connection|
      columns = connection.columns(:service_bookings).index_by(&:name)
      types = REFERENCES.keys.map(&:to_s).index_with(:integer).merge(
        {
          "id" => :integer, "booking_number" => :string, "service_address" => :jsonb,
          "vehicle_type" => :string, "vehicle_model" => :string, "battery_details" => :text,
          "customer_notes" => :text, "admin_notes" => :text, "estimated_price" => :decimal,
          "final_price" => :decimal, "payment_status" => :string, "booking_status" => :string,
          "confirmed_at" => :datetime, "completed_at" => :datetime, "rejection_reason" => :text,
          "reschedule_reason" => :text, "created_at" => :datetime, "updated_at" => :datetime
        }
      )

      assert_equal types, columns.transform_values(&:type)
      assert_equal (types.keys - REQUIRED_COLUMNS - %w[id created_at updated_at]).sort, columns.values.select(&:null).map(&:name).sort
      assert_equal "id", connection.primary_key(:service_bookings)
      assert_equal "jsonb", columns.fetch("service_address").sql_type
      (REFERENCES.keys.map(&:to_s) + [ "id" ]).each { |name| assert_equal "bigint", columns.fetch(name).sql_type }
      %w[estimated_price final_price].each do |name|
        column = columns.fetch(name)
        assert_equal [ 12, 2 ], [ column.precision, column.scale ]
      end
    end
  end

  test "database indexes the booking number both statuses and all seven foreign keys" do
    indexes = ServiceBooking.with_connection { |connection| connection.indexes(:service_bookings).index_by(&:name) }
    %w[booking_number booking_status payment_status].concat(REFERENCES.keys.map(&:to_s)).each do |column|
      index = indexes.fetch("index_service_bookings_on_#{column}")

      assert_equal [ column ], index.columns
      assert_equal column == "booking_number", index.unique
      assert_nil index.where
    end
  end

  private

  def reference_time
    Time.zone.local(2026, 1, 15, 10)
  end

  def create_slot(starts_at)
    ServiceSlot.create!(starts_at: starts_at, ends_at: starts_at + 1.hour, max_bookings: 2)
  end

  def create_address(user)
    Address.create!(
      user: user, full_name: "Sample Customer", phone: user.phone, address_line_1: "12 Battery Road",
      city: "Bengaluru", state: "Karnataka", pincode: "560001", address_type: :home
    )
  end

  def service_address
    { "location" => { "line" => "12 Battery Road", "city" => "Bengaluru" }, "directions" => [ "Main entrance" ] }
  end

  def common_attributes
    { booking_number: "BOOK-#{SecureRandom.hex(8)}", service_address: service_address }
  end

  def build_booking(**attributes)
    ServiceBooking.new(common_attributes.merge(
      user: @customer, service_type: @service_type, service_area: @service_area, requested_slot: @requested_slot,
      service_slot: @confirmed_slot, address: @address, confirmed_by: @confirmer
    ).merge(attributes))
  end

  def create_booking(**attributes)
    build_booking(**attributes).tap(&:save!)
  end

  def database_row(**attributes)
    common_attributes.merge(
      user_id: @customer.id, service_type_id: @service_type.id, service_area_id: @service_area.id,
      requested_slot_id: @requested_slot.id, service_slot_id: @confirmed_slot.id, address_id: @address.id,
      confirmed_by_id: @confirmer.id, booking_status: "pending", payment_status: "pending"
    ).merge(attributes)
  end

  def slot_ids(booking)
    booking.reload.attributes.values_at("requested_slot_id", "service_slot_id")
  end

  def assert_invalid_attribute(attribute, value, error)
    booking = build_booking(attribute => value)
    context = "Expected #{attribute}=#{value.inspect} to have a #{error.inspect} error"

    assert_not booking.valid?, context
    assert booking.errors.of_kind?(attribute, error), "#{context}, got #{booking.errors.to_hash}"
  end

  def assert_restricted(parent, association_name, booking, foreign_key)
    assert_not parent.destroy
    assert parent.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: association_name)
    assert parent.class.exists?(parent.id)
    assert_equal parent.id, booking.reload.public_send(foreign_key)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = database_row(**attributes)
    error = assert_raises(rails_class) do
      ServiceBooking.transaction(requires_new: true) { ServiceBooking.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "service_bookings", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
