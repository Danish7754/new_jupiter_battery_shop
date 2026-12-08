require "test_helper"

class ServiceTypeTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "service type with all required attributes is valid" do
    assert_predicate build_service_type, :valid?
  end

  test "name rejects nil empty and whitespace only values" do
    [ nil, "", "   " ].each do |value|
      assert_invalid_attribute :name, value, :blank
    end
  end

  test "nil empty and whitespace slugs are generated from a multiword uppercase name" do
    [ nil, "", "   " ].each do |value|
      service = build_service_type(name: "SAMPLE BATTERY CHECK", slug: value)

      assert_predicate service, :valid?
      assert_equal "sample-battery-check", service.slug
    end
  end

  test "generated slug persists and is preserved after the name changes" do
    service = build_service_type(name: "Sample Battery Check", slug: nil).tap(&:save!)

    assert_equal "sample-battery-check", service.reload.slug

    service.update!(name: "Renamed Sample Check")

    assert_equal "Renamed Sample Check", service.reload.name
    assert_equal "sample-battery-check", service.slug
  end

  test "explicit lowercase hyphenated and alphanumeric slugs are preserved" do
    %w[sample sample-battery-check sample-12v 123].each do |slug|
      service = build_service_type(slug: slug).tap(&:save!)

      assert_equal slug, service.reload.slug
    end
  end

  test "invalid explicit slug formats are rejected" do
    [
      "Uppercase", "with space", " padded ", "consecutive--hyphens",
      "-leading", "trailing-", "under_score", "special!", "café"
    ].each do |slug|
      assert_invalid_attribute :slug, slug, :invalid
    end
  end

  test "an unparameterizable name cannot leave a missing slug valid" do
    service = build_service_type(name: "!!!", slug: nil)

    assert_not service.valid?
    assert service.errors.of_kind?(:slug, :blank)
    assert_empty service.errors[:name]
  end

  test "duplicate explicit slugs are rejected" do
    service = build_service_type.tap(&:save!)

    assert_invalid_attribute :slug, service.slug, :taken
  end

  test "duplicate generated slugs are rejected without suffixes" do
    build_service_type(name: "Sample Battery Check", slug: nil).save!
    duplicate = build_service_type(name: "SAMPLE BATTERY CHECK", slug: nil)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:slug, :taken)
    assert_equal "sample-battery-check", duplicate.slug
  end

  test "distinct slugs allow services to share a name" do
    first = build_service_type.tap(&:save!)
    second = build_service_type(name: first.name, slug: "another-sample").tap(&:save!)

    assert_equal first.name, second.reload.name
    assert_not_equal first.slug, second.slug
  end

  test "nil and text descriptions persist" do
    [ nil, "Inspect the battery.\nRecord the result." ].each_with_index do |description, index|
      service = build_service_type(slug: "sample-#{index}", description: description).tap(&:save!)

      if description.nil?
        assert_nil service.reload.description
      else
        assert_equal description, service.reload.description
      end
    end
  end

  test "zero positive integer and decimal base prices persist precisely" do
    [ 0, 10, BigDecimal("12.34") ].each_with_index do |price, index|
      service = build_service_type(slug: "price-sample-#{index}", base_price: price).tap(&:save!)

      assert_instance_of BigDecimal, service.reload.base_price
      assert_equal BigDecimal(price.to_s), service.base_price
    end
  end

  test "negative nil and nonnumeric base prices are rejected" do
    assert_invalid_attribute :base_price, BigDecimal("-0.01"), :greater_than_or_equal_to
    assert_invalid_attribute :base_price, nil, :blank
    assert_invalid_attribute :base_price, "not-a-number", :not_a_number
  end

  test "NaN and both infinities cause a base price error without raising" do
    %w[NaN Infinity -Infinity].each do |value|
      assert_invalid_attribute :base_price, BigDecimal(value), "must be a finite number"
    end
  end

  test "positive integer durations are accepted" do
    [ 1, 15 ].each do |duration|
      assert_predicate build_service_type(duration_minutes: duration), :valid?
    end
  end

  test "zero negative nil and nonnumeric durations are rejected" do
    assert_invalid_attribute :duration_minutes, 0, :greater_than
    assert_invalid_attribute :duration_minutes, -1, :greater_than
    assert_invalid_attribute :duration_minutes, nil, :blank
    assert_invalid_attribute :duration_minutes, "not-a-number", :not_a_number
  end

  test "fractional durations are rejected even if the reader casts them to a positive integer" do
    [ "15.5", BigDecimal("15.5") ].each do |value|
      service = build_service_type(duration_minutes: value)

      assert_equal 15, service.duration_minutes
      assert_equal value, service.duration_minutes_before_type_cast
      assert_not service.valid?
      assert service.errors.of_kind?(:duration_minutes, :not_an_integer)
    end
  end

  test "active status defaults to true and accepts explicit and cast booleans" do
    assert_equal true, build_service_type.is_active

    { true => true, false => false, "1" => true, "0" => false }.each do |value, expected|
      service = build_service_type(is_active: value)

      assert_equal expected, service.is_active
      assert_predicate service, :valid?
    end

    assert_invalid_attribute :is_active, nil, :inclusion
    assert_invalid_attribute :is_active, "", :inclusion
  end

  test "active and inactive scopes reflect persisted status changes" do
    active = build_service_type(is_active: true).tap(&:save!)
    inactive = build_service_type(slug: "inactive-sample", is_active: false).tap(&:save!)
    services = ServiceType.where(id: [ active.id, inactive.id ])

    assert_equal [ active.id ], services.active.ids
    assert_equal [ inactive.id ], services.inactive.ids

    active.update!(is_active: false)
    inactive.update!(is_active: true)

    assert_equal [ inactive.id ], services.active.ids
    assert_equal [ active.id ], services.inactive.ids
  end

  test "free identifies a zero base price" do
    assert_equal true, build_service_type(base_price: 0).free?
    assert_equal false, build_service_type(base_price: BigDecimal("0.01")).free?
    assert_equal false, build_service_type(base_price: nil).free?
  end

  test "original service names persist as ordinary service types" do
    %w[Installation Repair Testing AMC].each do |name|
      service = build_service_type(name: name, slug: nil).tap(&:save!)

      assert_equal name, service.reload.name
      assert_equal name.downcase, service.slug
    end
  end

  test "database rejects duplicate slugs through the unique index" do
    ServiceType.insert!(service_attributes)
    result = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation)

    assert_equal "index_service_types_on_slug", constraint_name(result)
  end

  test "database rejects a negative base price by the named check" do
    result = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation, base_price: BigDecimal("-0.01")
    )

    assert_equal "service_types_base_price_check", constraint_name(result)
  end

  test "database rejects zero and negative durations by the named check" do
    [ 0, -1 ].each do |duration|
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, duration_minutes: duration)

      assert_equal "service_types_duration_minutes_check", constraint_name(result)
    end
  end

  test "database rejects nulls in each required business column" do
    %i[name slug base_price duration_minutes is_active].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database accepts null descriptions zero prices and positive durations" do
    result = ServiceType.insert!(service_attributes(description: nil, base_price: 0, duration_minutes: 1), returning: %w[id])
    service = ServiceType.find(result.rows.first.first)

    assert_nil service.description
    assert_equal BigDecimal("0"), service.base_price
    assert_equal 1, service.duration_minutes
    assert_predicate service.created_at, :present?
    assert_predicate service.updated_at, :present?
  end

  test "database supplies true when active status is genuinely omitted" do
    row = service_attributes.except(:is_active)
    result = ServiceType.insert!(row, returning: %w[is_active])

    assert_equal [ [ true ] ], result.rows
  end

  test "database has the expected column types and decimal precision" do
    columns = ServiceType.with_connection { |connection| connection.columns(:service_types).index_by(&:name) }
    assert_equal(
      {
        "id" => :integer, "name" => :string, "slug" => :string, "description" => :text,
        "base_price" => :decimal, "duration_minutes" => :integer, "is_active" => :boolean,
        "created_at" => :datetime, "updated_at" => :datetime
      },
      columns.transform_values(&:type)
    )
    price = columns.fetch("base_price")

    assert_equal 12, price.precision
    assert_equal 2, price.scale
    assert_equal "bigint", columns.fetch("id").sql_type
    assert_not columns.fetch("created_at").null
    assert_not columns.fetch("updated_at").null
  end

  test "database has a standard id primary key and an unconditional unique slug index" do
    ServiceType.with_connection do |connection|
      assert_equal "id", connection.primary_key(:service_types)
      index = connection.indexes(:service_types).find { |candidate| candidate.name == "index_service_types_on_slug" }

      assert index, "Expected a slug index"
      assert_predicate index, :unique
      assert_equal [ "slug" ], index.columns
      assert_nil index.where
    end
  end

  private

  def service_attributes(**overrides)
    {
      name: "Sample Service", slug: "sample-service", base_price: BigDecimal("12.34"),
      duration_minutes: 15, is_active: true
    }.merge(overrides)
  end

  def build_service_type(**attributes)
    ServiceType.new(service_attributes(**attributes))
  end

  def assert_invalid_attribute(attribute, value, error)
    service = build_service_type(attribute => value)
    context = "Expected #{attribute}=#{value.inspect} to have a #{error.inspect} error"

    assert_not service.valid?, context
    assert service.errors.of_kind?(attribute, error), "#{context}, got #{service.errors.to_hash}"
  end

  def assert_database_violation(rails_class, postgres_class, **overrides)
    row = service_attributes(**overrides)
    error = assert_raises(rails_class) do
      ServiceType.transaction(requires_new: true) { ServiceType.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "service_types", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
