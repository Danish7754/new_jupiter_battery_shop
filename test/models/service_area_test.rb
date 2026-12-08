require "test_helper"

class ServiceAreaTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  # Presence and pincode format

  test "service area with valid attributes is valid" do
    assert_predicate ServiceArea.new(valid_location), :valid?
  end

  test "area name city and pincode reject blank and nil values" do
    %i[area_name city pincode].each do |attribute|
      [ "   ", nil ].each do |value|
        assert_invalid_attribute attribute, value, :blank
      end
    end
  end

  test "pincode accepts six digits starting with a nonzero digit" do
    %w[100000 560001 999999].each do |pincode|
      assert_predicate ServiceArea.new(valid_location(pincode: pincode)), :valid?
    end
  end

  test "pincode rejects incorrect lengths and alphabetic characters" do
    %w[12345 1234567 12A456 ABCDEF].each do |pincode|
      assert_invalid_attribute :pincode, pincode, :invalid
    end
  end

  test "pincode rejects a leading zero embedded whitespace and a trailing newline" do
    [ "012345", "12 345", "123456\n" ].each do |pincode|
      assert_invalid_attribute :pincode, pincode, :invalid
    end
  end

  # Scoped uniqueness

  test "model rejects a duplicate city pincode and area name" do
    create_service_area

    assert_invalid_attribute :area_name, valid_location.fetch(:area_name), :taken
  end

  test "different area names can share a city and pincode" do
    create_service_area

    assert_predicate create_service_area(area_name: "Other Area"), :persisted?
  end

  test "the same area name and pincode can be used in different cities" do
    create_service_area

    assert_predicate create_service_area(city: "Other City"), :persisted?
  end

  test "the same area name and city can be used with different pincodes" do
    create_service_area

    assert_predicate create_service_area(pincode: "560002"), :persisted?
  end

  # Charges and boolean flags

  test "delivery charge accepts zero positive integers and positive decimals" do
    [ 0, 25, BigDecimal("25.75") ].each do |charge|
      assert_predicate ServiceArea.new(valid_location(delivery_charge: charge)), :valid?
    end
  end

  test "delivery charge rejects negative values" do
    assert_invalid_attribute :delivery_charge, BigDecimal("-0.01"), :greater_than_or_equal_to
  end

  test "delivery charge rejects nil" do
    assert_invalid_attribute :delivery_charge, nil, :blank
  end

  test "delivery charge rejects nonnumeric input" do
    assert_invalid_attribute :delivery_charge, "not-a-number", :not_a_number
  end

  test "boolean flags each accept true and false" do
    %i[delivery_available service_available is_active].each do |attribute|
      [ true, false ].each do |value|
        area = ServiceArea.new(valid_location(attribute => value))

        assert_predicate area, :valid?, "#{attribute} should accept #{value}"
        assert_equal value, area[attribute]
      end
    end
  end

  test "boolean flags each reject nil" do
    %i[delivery_available service_available is_active].each do |attribute|
      assert_invalid_attribute attribute, nil, :inclusion
    end
  end

  # Defaults

  test "new service area has application visible defaults" do
    assert_service_area_defaults ServiceArea.new
  end

  test "database supplies defaults when the flags and charge are omitted" do
    ServiceArea.insert!(valid_location)

    assert_service_area_defaults ServiceArea.find_by!(valid_location)
  end

  # Scopes and business helpers

  test "active and inactive scopes return only areas with the corresponding status" do
    active = create_service_area(is_active: true)
    inactive = create_service_area(area_name: "Inactive Area", is_active: false)
    areas = ServiceArea.where(id: [ active.id, inactive.id ])

    assert_equal [ active.id ], areas.active.ids
    assert_equal [ inactive.id ], areas.inactive.ids
  end

  test "deliverable and serviceable scopes and helpers agree for all eight flag combinations" do
    combinations = [ true, false ].repeated_permutation(3).map do |active, delivery, service|
      area = create_service_area(
        area_name: "Area #{active} #{delivery} #{service}",
        is_active: active,
        delivery_available: delivery,
        service_available: service
      )

      [ area, active, delivery, service ]
    end
    areas = ServiceArea.where(id: combinations.map { |area, *| area.id })
    deliverable_ids = areas.deliverable.ids
    serviceable_ids = areas.serviceable.ids

    combinations.each do |area, active, delivery, service|
      area.reload
      flags = "is_active=#{active}, delivery_available=#{delivery}, service_available=#{service}"

      assert_equal active && delivery, area.deliverable?, "deliverable? with #{flags}"
      assert_equal active && service, area.serviceable?, "serviceable? with #{flags}"
      assert_equal area.deliverable?, deliverable_ids.include?(area.id), "deliverable scope with #{flags}"
      assert_equal area.serviceable?, serviceable_ids.include?(area.id), "serviceable scope with #{flags}"
    end
  end

  # PostgreSQL constraints and schema

  test "database rejects negative delivery charges with the named check" do
    result = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation, delivery_charge: BigDecimal("-0.01")
    )

    assert_equal "service_areas_delivery_charge_check", result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database rejects duplicate city pincode and area name" do
    ServiceArea.insert!(valid_location)
    result = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation)

    assert_equal "index_service_areas_on_city_and_pincode_and_area_name",
      result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database rejects null values in each required service area column" do
    %i[area_name city pincode delivery_available service_available delivery_charge is_active].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database accepts explicit zero charge and false flags" do
    ServiceArea.insert!(valid_location(
      delivery_charge: 0, delivery_available: false, service_available: false, is_active: false
    ))
    area = ServiceArea.find_by!(valid_location)

    assert_equal BigDecimal("0"), area.delivery_charge
    assert_equal false, area.delivery_available
    assert_equal false, area.service_available
    assert_equal false, area.is_active
  end

  test "database indexes match the model uniqueness scope and pincode lookup" do
    indexes = ServiceArea.with_connection { |connection| connection.indexes(:service_areas) }.index_by(&:name)
    composite = indexes.fetch("index_service_areas_on_city_and_pincode_and_area_name")
    pincode = indexes.fetch("index_service_areas_on_pincode")
    uniqueness = ServiceArea.validators_on(:area_name).find do |validator|
      validator.is_a?(ActiveRecord::Validations::UniquenessValidator)
    end

    assert_predicate composite, :unique
    assert_nil composite.where
    assert_equal %w[city pincode area_name], composite.columns
    assert uniqueness, "Expected an area_name uniqueness validator"
    assert_equal composite.columns, uniqueness.options.fetch(:scope).map(&:to_s) + [ "area_name" ]
    assert_not pincode.unique
    assert_nil pincode.where
    assert_equal [ "pincode" ], pincode.columns
  end

  test "delivery charge database column is decimal with precision twelve and scale two" do
    charge = ServiceArea.with_connection do |connection|
      connection.columns(:service_areas).find { |column| column.name == "delivery_charge" }
    end

    assert_equal :decimal, charge&.type
    assert_equal 12, charge.precision
    assert_equal 2, charge.scale
  end

  private

  def valid_location(**attributes)
    { area_name: "Test Area", city: "Test City", pincode: "560001" }.merge(attributes)
  end

  def create_service_area(**attributes)
    ServiceArea.create!(valid_location(**attributes))
  end

  def assert_invalid_attribute(attribute, value, error)
    area = ServiceArea.new(valid_location(attribute => value))

    assert_not area.valid?, "Expected #{attribute} to reject #{value.inspect}"
    assert area.errors.of_kind?(attribute, error), "Expected #{attribute} to have a #{error} error"
  end

  def assert_service_area_defaults(area)
    assert_equal false, area.delivery_available
    assert_equal false, area.service_available
    assert_equal BigDecimal("0"), area.delivery_charge
    assert_equal true, area.is_active
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    error = assert_raises(rails_class) do
      ServiceArea.transaction(requires_new: true) { ServiceArea.insert!(valid_location(**attributes)) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "service_areas", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end
end
