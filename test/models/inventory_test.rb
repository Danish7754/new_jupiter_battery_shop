require "test_helper"

class InventoryTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    suffix = SecureRandom.hex(8)
    @category = Category.create!(name: "Inventory Category #{suffix}")
    @brand = Brand.create!(name: "Inventory Brand #{suffix}")
    @product = create_product
  end

  # Associations and record integrity

  test "inventory with valid attributes is valid" do
    assert_predicate build_inventory, :valid?
  end

  test "inventory belongs to product" do
    inventory = build_inventory

    assert_equal :belongs_to, Inventory.reflect_on_association(:product).macro
    assert_equal @product, inventory.product
  end

  test "product is required" do
    inventory = build_inventory(product: nil)

    assert_not inventory.valid?
    assert inventory.errors.of_kind?(:product, :blank)
  end

  test "product has one inventory" do
    inventory = create_inventory

    assert_equal :has_one, Product.reflect_on_association(:inventory).macro
    assert_equal inventory, @product.reload.inventory
  end

  test "duplicate inventory for the same product is rejected" do
    create_inventory
    duplicate = build_inventory

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:product_id, :taken)
  end

  test "product destruction is restricted while inventory exists" do
    create_inventory

    assert_not @product.destroy
    assert_predicate @product, :persisted?
    assert @product.errors.of_kind?(:base, :"restrict_dependent_destroy.has_one")
  end

  # Defaults

  test "new inventory has application-visible defaults" do
    inventory = Inventory.new

    assert_equal 0, inventory.quantity
    assert_equal 0, inventory.reserved_quantity
    assert_equal 5, inventory.low_stock_threshold
  end

  test "database persists inventory defaults" do
    Inventory.insert!({ product_id: @product.id })
    inventory = Inventory.find_by!(product_id: @product.id)

    assert_equal 0, inventory.quantity
    assert_equal 0, inventory.reserved_quantity
    assert_equal 5, inventory.low_stock_threshold
  end

  # Attribute validations

  test "stock quantities reject negative values" do
    stock_attributes.each do |attribute|
      inventory = build_inventory(attribute => -1)

      assert_not inventory.valid?, "#{attribute} should reject a negative value"
      assert inventory.errors.of_kind?(attribute, :greater_than_or_equal_to)
    end
  end

  test "stock quantities reject nil values" do
    stock_attributes.each do |attribute|
      inventory = build_inventory(attribute => nil)

      assert_not inventory.valid?, "#{attribute} should reject nil"
      assert inventory.errors.of_kind?(attribute, :blank)
    end
  end

  test "stock quantities reject decimal values" do
    stock_attributes.each do |attribute|
      inventory = build_inventory(attribute => 1.5)

      assert_not inventory.valid?, "#{attribute} should reject a decimal value"
      assert inventory.errors.of_kind?(attribute, :not_an_integer)
    end
  end

  test "stock quantities reject nonnumeric values" do
    stock_attributes.each do |attribute|
      inventory = build_inventory(attribute => "not-a-number")

      assert_not inventory.valid?, "#{attribute} should reject a nonnumeric value"
      assert inventory.errors.of_kind?(attribute, :not_a_number)
    end
  end

  # Boundary conditions

  test "reserved quantity greater than total quantity is rejected" do
    inventory = build_inventory(quantity: 5, reserved_quantity: 6)

    assert_not inventory.valid?
    assert_includes inventory.errors[:reserved_quantity], "cannot exceed total quantity"
  end

  test "reserved quantity equal to total quantity is accepted" do
    assert_predicate build_inventory(quantity: 5, reserved_quantity: 5), :valid?
  end

  test "zero total and reserved quantities are accepted" do
    assert_predicate build_inventory(quantity: 0, reserved_quantity: 0), :valid?
  end

  test "zero low stock threshold is accepted" do
    assert_predicate build_inventory(low_stock_threshold: 0), :valid?
  end

  # Business methods

  test "available quantity subtracts reserved quantity" do
    assert_equal 7, build_inventory(quantity: 10, reserved_quantity: 3).available_quantity
  end

  test "in stock is true when available stock is positive" do
    assert_predicate build_inventory(quantity: 2, reserved_quantity: 1), :in_stock?
  end

  test "in stock is false when available stock is zero" do
    assert_not build_inventory(quantity: 2, reserved_quantity: 2).in_stock?
  end

  test "out of stock is true when available stock is zero" do
    assert_predicate build_inventory(quantity: 2, reserved_quantity: 2), :out_of_stock?
  end

  test "out of stock is false when available stock is positive" do
    assert_not build_inventory(quantity: 2, reserved_quantity: 1).out_of_stock?
  end

  test "low stock is true below the threshold while stock is positive" do
    assert_predicate build_inventory(quantity: 4, reserved_quantity: 1, low_stock_threshold: 5), :low_stock?
  end

  test "low stock is true at the exact threshold" do
    assert_predicate build_inventory(quantity: 7, reserved_quantity: 2, low_stock_threshold: 5), :low_stock?
  end

  test "low stock is false above the threshold" do
    assert_not build_inventory(quantity: 6, reserved_quantity: 0, low_stock_threshold: 5).low_stock?
  end

  test "low stock is false when available quantity is zero" do
    assert_not build_inventory(quantity: 5, reserved_quantity: 5, low_stock_threshold: 5).low_stock?
  end

  # PostgreSQL constraints

  test "database rejects negative quantity" do
    assert_named_check_violation({ quantity: -1 }, "inventories_quantity_check")
  end

  test "database rejects negative reserved quantity" do
    assert_named_check_violation({ reserved_quantity: -1 }, "inventories_reserved_quantity_check")
  end

  test "database rejects negative low stock threshold" do
    assert_named_check_violation({ low_stock_threshold: -1 }, "inventories_low_stock_threshold_check")
  end

  test "database rejects reserved quantity exceeding total quantity" do
    assert_named_check_violation(
      { quantity: 2, reserved_quantity: 3 },
      "inventories_reserved_quantity_limit_check"
    )
  end

  test "database unique index rejects duplicate product id" do
    create_inventory
    result = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation)

    assert_equal "index_inventories_on_product_id", constraint_name(result)
  end

  test "database foreign key rejects nonexistent product id" do
    result = assert_database_violation(
      ActiveRecord::InvalidForeignKey,
      PG::ForeignKeyViolation,
      product_id: 9_000_000_000
    )

    assert_equal "fk_rails_e94eb46135", constraint_name(result)
  end

  test "database rejects null required inventory columns" do
    %i[product_id quantity reserved_quantity low_stock_threshold].each do |column|
      result = assert_database_violation(
        ActiveRecord::NotNullViolation,
        PG::NotNullViolation,
        column => nil
      )

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  private

  def create_product
    suffix = SecureRandom.hex(8)
    Product.create!(
      category: @category,
      brand: @brand,
      name: "Inventory Battery #{suffix}",
      sku: "INV-#{suffix}",
      capacity_ah: 150,
      mrp: 12_500,
      selling_price: 11_000
    )
  end

  def build_inventory(attributes = {})
    Inventory.new({
      product: @product,
      quantity: 10,
      reserved_quantity: 2,
      low_stock_threshold: 5
    }.merge(attributes))
  end

  def create_inventory(attributes = {})
    build_inventory(attributes).tap(&:save!)
  end

  def stock_attributes
    %i[quantity reserved_quantity low_stock_threshold]
  end

  def assert_named_check_violation(attributes, expected_constraint)
    result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, **attributes)

    assert_equal expected_constraint, constraint_name(result)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = {
      product_id: @product.id,
      quantity: 10,
      reserved_quantity: 2,
      low_stock_threshold: 5
    }.merge(attributes)

    error = assert_raises(rails_class) do
      Inventory.transaction(requires_new: true) { Inventory.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    assert_equal "inventories", error.cause.result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    error.cause.result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
