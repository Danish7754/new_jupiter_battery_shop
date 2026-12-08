require "test_helper"

class ServiceSlotTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "slot with the required attributes and an ordered time range is valid" do
    assert_predicate build_slot, :valid?
  end

  %i[starts_at ends_at].each do |attribute|
    test "#{attribute} rejects nil blank and unparseable input without a comparison error" do
      [ nil, "", "   ", "not a datetime" ].each do |value|
        slot = build_slot(attribute => value)
        context = "Expected #{attribute} to reject #{value.inspect}"

        assert_not slot.valid?, context
        assert slot.errors.of_kind?(attribute, :blank), context
        assert_not slot.errors.of_kind?(:ends_at, "must be after starts_at"), context
      end
    end
  end

  test "end time must be strictly after the start time" do
    [ reference_time, reference_time - 1.second ].each do |ends_at|
      assert_invalid_attribute :ends_at, ends_at, "must be after starts_at"
    end
  end

  test "a slot crossing midnight is valid and has the correct duration" do
    starts_at = Time.zone.local(2026, 1, 15, 23, 45)
    ends_at = Time.zone.local(2026, 1, 16, 0, 15)
    slot = create_slot(starts_at: starts_at, ends_at: ends_at)

    assert_equal 30, slot.reload.duration_minutes
  end

  test "past slots remain valid historical records" do
    travel_to reference_time do
      slot = create_slot(starts_at: 2.hours.ago, ends_at: 1.hour.ago)

      assert_operator slot.reload.ends_at, :<, Time.current
    end
  end

  test "identical start and end pairs are rejected by scoped uniqueness" do
    create_slot

    duplicate = build_slot

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:starts_at, :taken)
  end

  test "distinct time ranges may share a start or end time or partially overlap" do
    create_slot
    ranges = [
      [ reference_time, reference_time + 90.minutes ],
      [ reference_time + 30.minutes, reference_time + 1.hour ],
      [ reference_time + 45.minutes, reference_time + 75.minutes ]
    ]

    ranges.each do |starts_at, ends_at|
      slot = create_slot(starts_at: starts_at, ends_at: ends_at).reload

      assert_equal [ starts_at, ends_at ], [ slot.starts_at, slot.ends_at ]
    end
  end

  test "the same clock times are accepted on different dates" do
    create_slot
    next_day = create_slot(starts_at: reference_time + 1.day, ends_at: reference_time + 1.day + 1.hour)

    assert_equal reference_time + 1.day, next_day.reload.starts_at
  end

  test "updating capacity without changing the time range is allowed" do
    slot = create_slot

    slot.update!(max_bookings: 5)
    slot.reload

    assert_equal 5, slot.max_bookings
    assert_equal [ reference_time, reference_time + 1.hour ], [ slot.starts_at, slot.ends_at ]
  end

  test "max bookings accepts positive integers including one" do
    [ 1, 5 ].each do |value|
      assert_predicate build_slot(max_bookings: value), :valid?
    end
  end

  test "max bookings rejects zero negative nil and nonnumeric values" do
    assert_invalid_attribute :max_bookings, 0, :greater_than
    assert_invalid_attribute :max_bookings, -1, :greater_than
    assert_invalid_attribute :max_bookings, nil, :blank
    assert_invalid_attribute :max_bookings, "not-a-number", :not_a_number
  end

  test "fractional capacity is rejected even if the reader casts it to a positive integer" do
    [ "1.5", BigDecimal("1.5") ].each do |value|
      slot = build_slot(max_bookings: value)

      assert_equal 1, slot.max_bookings
      assert_equal value, slot.max_bookings_before_type_cast
      assert_not slot.valid?
      assert slot.errors.of_kind?(:max_bookings, :not_an_integer)
    end
  end

  test "active status defaults to true and accepts explicit and cast booleans" do
    assert_equal true, ServiceSlot.new.is_active

    { true => true, false => false, "1" => true, "0" => false }.each do |value, expected|
      slot = build_slot(is_active: value)

      assert_equal expected, slot.is_active
      assert_predicate slot, :valid?
    end

    assert_invalid_attribute :is_active, nil, :inclusion
    assert_invalid_attribute :is_active, "", :inclusion
  end

  test "active and inactive scopes track persisted status changes" do
    active = create_slot(is_active: true)
    inactive = create_slot(ends_at: reference_time + 90.minutes, is_active: false)
    slots = ServiceSlot.where(id: [ active.id, inactive.id ])

    assert_equal [ active.id ], slots.active.ids
    assert_equal [ inactive.id ], slots.inactive.ids

    active.update!(is_active: false)
    inactive.update!(is_active: true)

    assert_equal [ inactive.id ], slots.active.ids
    assert_equal [ active.id ], slots.inactive.ids
  end

  test "upcoming includes strictly future slots regardless of active status" do
    travel_to reference_time do
      now = Time.current
      past = create_slot(starts_at: now - 2.hours, ends_at: now - 1.hour)
      ongoing = create_slot(starts_at: now - 30.minutes, ends_at: now + 30.minutes)
      starting_now = create_slot(starts_at: now, ends_at: now + 1.hour)
      future = create_slot(starts_at: now + 1.second, ends_at: now + 1.hour)
      inactive_future = create_slot(starts_at: now + 30.minutes, ends_at: now + 1.hour, is_active: false)
      slots = ServiceSlot.where(id: [ past, ongoing, starting_now, future, inactive_future ].map(&:id))

      assert_equal [ future.id, inactive_future.id ].sort, slots.upcoming.ids.sort
    end
  end

  test "upcoming evaluates the current time each time the scope is invoked" do
    slot = create_slot
    slots = ServiceSlot.where(id: slot.id)

    travel_to(slot.starts_at - 1.second) do
      assert_equal [ slot.id ], slots.upcoming.ids
    end

    travel_to(slot.starts_at) do
      assert_empty slots.upcoming.ids
    end
  end

  test "chronological sorts by start time and composes with active and upcoming" do
    travel_to reference_time do
      now = Time.current
      later = create_slot(starts_at: now + 2.hours, ends_at: now + 3.hours)
      inactive = create_slot(starts_at: now + 90.minutes, ends_at: now + 2.hours, is_active: false)
      earlier = create_slot(starts_at: now + 1.hour, ends_at: now + 2.hours)
      past = create_slot(starts_at: now - 2.hours, ends_at: now - 1.hour)
      slots = ServiceSlot.where(id: [ later, inactive, earlier, past ].map(&:id))

      assert_equal [ past.id, earlier.id, inactive.id, later.id ], slots.chronological.ids
      assert_equal [ earlier.id, later.id ], slots.active.upcoming.chronological.ids
    end
  end

  test "duration minutes preserves whole and fractional minutes" do
    { 30.minutes => 30, 60.minutes => 60, 90.minutes => 90, 90.seconds => 1.5 }.each do |duration, expected|
      slot = build_slot(ends_at: reference_time + duration)

      assert_equal expected, slot.duration_minutes
    end
  end

  test "duration minutes is nil when either endpoint is missing" do
    assert_nil build_slot(starts_at: nil).duration_minutes
    assert_nil build_slot(ends_at: nil).duration_minutes
  end

  test "upcoming predicate requires a start strictly after the current time" do
    travel_to reference_time do
      now = Time.current

      assert_equal true, build_slot(starts_at: now + 1.second).upcoming?
      assert_equal false, build_slot(starts_at: now).upcoming?
      assert_equal false, build_slot(starts_at: now - 1.second).upcoming?
      assert_equal false, build_slot(starts_at: nil).upcoming?
    end
  end

  test "expired predicate is true at and after the end boundary" do
    travel_to reference_time do
      now = Time.current

      assert_equal false, build_slot(starts_at: now + 1.minute, ends_at: now + 2.minutes).expired?
      assert_equal false, build_slot(starts_at: now - 1.minute, ends_at: now + 1.second).expired?
      assert_equal true, build_slot(starts_at: now - 1.minute, ends_at: now).expired?
      assert_equal true, build_slot(starts_at: now - 1.minute, ends_at: now - 1.second).expired?
      assert_equal false, build_slot(ends_at: nil).expired?
    end
  end

  test "bookable predicate requires an active slot with a strictly future start" do
    travel_to reference_time do
      now = Time.current
      future = { starts_at: now + 1.second, ends_at: now + 1.hour }

      assert_equal true, build_slot(**future, is_active: true).bookable?
      assert_equal false, build_slot(**future, is_active: false).bookable?
      assert_equal false, build_slot(starts_at: now, is_active: true).bookable?
      assert_equal false, build_slot(starts_at: now - 1.minute, is_active: true).bookable?
      assert_equal false, build_slot(starts_at: now - 1.hour, ends_at: now - 1.second, is_active: true).bookable?
      assert_equal false, build_slot(starts_at: nil, is_active: true).bookable?
    end
  end

  test "database rejects duplicate time ranges through the composite unique index" do
    ServiceSlot.insert!(slot_attributes)
    result = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation)

    assert_equal "index_service_slots_on_starts_at_and_ends_at", constraint_name(result)
  end

  test "database accepts distinct time range combinations" do
    rows = [
      slot_attributes,
      slot_attributes(ends_at: reference_time + 90.minutes),
      slot_attributes(starts_at: reference_time + 30.minutes)
    ]
    result = ServiceSlot.insert_all!(rows, returning: %w[id])

    assert_equal 3, result.rows.size
    assert_equal 3, result.rows.uniq.size
  end

  test "database rejects identical or reversed timestamps through the named time range check" do
    [ reference_time, reference_time - 1.second ].each do |ends_at|
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, ends_at: ends_at)

      assert_equal "service_slots_time_range_check", constraint_name(result)
    end
  end

  test "database rejects zero and negative capacity through the named capacity check" do
    [ 0, -1 ].each do |capacity|
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, max_bookings: capacity)

      assert_equal "service_slots_max_bookings_check", constraint_name(result)
    end
  end

  test "database rejects nulls in each required business column" do
    %i[starts_at ends_at max_bookings is_active].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database defaults active to true when the insert omits the column" do
    result = ServiceSlot.insert!(slot_attributes.except(:is_active), returning: %w[id is_active])
    id, active = result.rows.fetch(0)
    slot = ServiceSlot.find(id)

    assert_equal true, active
    assert_equal true, slot.is_active
    assert_predicate slot.created_at, :present?
    assert_predicate slot.updated_at, :present?
  end

  test "database columns have the expected types and standard primary key and timestamps" do
    ServiceSlot.with_connection do |connection|
      columns = connection.columns(:service_slots).index_by(&:name)

      assert_equal(
        {
          "id" => :integer, "starts_at" => :datetime, "ends_at" => :datetime, "max_bookings" => :integer,
          "is_active" => :boolean, "created_at" => :datetime, "updated_at" => :datetime
        },
        columns.transform_values(&:type)
      )
      assert_equal "id", connection.primary_key(:service_slots)
      assert_equal "bigint", columns.fetch("id").sql_type
      assert_not columns.fetch("created_at").null
      assert_not columns.fetch("updated_at").null
    end
  end

  test "database has a unique composite range index and a standalone start index" do
    indexes = ServiceSlot.with_connection { |connection| connection.indexes(:service_slots).index_by(&:name) }
    range_index = indexes.fetch("index_service_slots_on_starts_at_and_ends_at")
    starts_at_index = indexes.fetch("index_service_slots_on_starts_at")

    assert_equal %w[starts_at ends_at], range_index.columns
    assert_predicate range_index, :unique
    assert_nil range_index.where
    assert_equal [ "starts_at" ], starts_at_index.columns
    assert_not starts_at_index.unique
    assert_nil starts_at_index.where
  end

  private

  def reference_time
    Time.zone.local(2026, 1, 15, 12)
  end

  def slot_attributes(**overrides)
    {
      starts_at: reference_time, ends_at: reference_time + 1.hour, max_bookings: 2, is_active: true
    }.merge(overrides)
  end

  def build_slot(**attributes)
    ServiceSlot.new(slot_attributes(**attributes))
  end

  def create_slot(**attributes)
    ServiceSlot.create!(slot_attributes(**attributes))
  end

  def assert_invalid_attribute(attribute, value, error)
    slot = build_slot(attribute => value)
    context = "Expected #{attribute}=#{value.inspect} to have a #{error.inspect} error"

    assert_not slot.valid?, context
    assert slot.errors.of_kind?(attribute, error), "#{context}, got #{slot.errors.to_hash}"
  end

  def assert_database_violation(rails_class, postgres_class, **overrides)
    row = slot_attributes(**overrides)
    error = assert_raises(rails_class) do
      ServiceSlot.transaction(requires_new: true) { ServiceSlot.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "service_slots", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
