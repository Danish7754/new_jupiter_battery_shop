require "test_helper"

class CartItemTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    suffix = SecureRandom.hex(8)
    @category = Category.create!(name: "Cart Item Category #{suffix}")
    @brand = Brand.create!(name: "Cart Item Brand #{suffix}")
    @cart = Cart.create!
    @product = create_product
  end

  # Associations

  test "cart item with valid attributes is valid" do
    assert_predicate build_cart_item, :valid?
  end

  test "cart is required" do
    assert_invalid_attribute :cart, nil, :blank
  end

  test "product is required" do
    assert_invalid_attribute :product, nil, :blank
  end

  test "cart item belongs to cart and product" do
    cart = CartItem.reflect_on_association(:cart)
    product = CartItem.reflect_on_association(:product)

    assert_equal :belongs_to, cart&.macro
    assert_equal Cart, cart.klass
    assert_equal :belongs_to, product&.macro
    assert_equal Product, product.klass
  end

  test "cart has many cart items with dependent destruction" do
    association = Cart.reflect_on_association(:cart_items)

    assert_equal :has_many, association&.macro
    assert_equal CartItem, association.klass
    assert_equal :destroy, association.options[:dependent]
  end

  test "cart has many products through cart items" do
    association = Cart.reflect_on_association(:products)

    assert_equal :has_many, association&.macro
    assert_equal Product, association.klass
    assert_equal :cart_items, association.options[:through]
  end

  test "product has many cart items with restricted destruction" do
    association = Product.reflect_on_association(:cart_items)

    assert_equal :has_many, association&.macro
    assert_equal CartItem, association.klass
    assert_equal :restrict_with_error, association.options[:dependent]
  end

  test "persisted associations return the correct records" do
    item = create_cart_item
    other_cart = Cart.create!
    other_product = create_product
    create_cart_item(cart: other_cart, product: other_product)

    assert_equal @cart, item.reload.cart
    assert_equal @product, item.product
    assert_equal [ item ], @cart.reload.cart_items.to_a
    assert_equal [ @product ], @cart.products.to_a
    assert_equal [ item ], @product.reload.cart_items.to_a
  end

  # Defaults and quantity validations

  test "new cart item has application-visible defaults" do
    item = CartItem.new(cart: @cart, product: @product)

    assert_equal 1, item.quantity
    assert_equal 0, item.exchange_quantity
  end

  test "database supplies both quantity defaults when columns are omitted" do
    CartItem.insert!({ cart_id: @cart.id, product_id: @product.id })
    item = CartItem.find_by!(cart: @cart, product: @product)

    assert_equal 1, item.quantity
    assert_equal 0, item.exchange_quantity
  end

  test "purchase quantity rejects zero" do
    assert_invalid_attribute :quantity, 0, :greater_than
  end

  test "purchase quantity rejects negative values" do
    assert_invalid_attribute :quantity, -1, :greater_than
  end

  test "purchase quantity rejects nil" do
    assert_invalid_attribute :quantity, nil, :blank
  end

  test "purchase quantity rejects decimal values" do
    assert_invalid_attribute :quantity, 1.5, :not_an_integer
  end

  test "purchase quantity rejects nonnumeric values" do
    assert_invalid_attribute :quantity, "not-a-number", :not_a_number
  end

  test "purchase quantity accepts one" do
    assert_predicate build_cart_item(quantity: 1), :valid?
  end

  test "exchange quantity accepts zero" do
    assert_predicate build_cart_item(exchange_quantity: 0), :valid?
  end

  test "exchange quantity rejects negative values" do
    assert_invalid_attribute :exchange_quantity, -1, :greater_than_or_equal_to
  end

  test "exchange quantity rejects nil" do
    assert_invalid_attribute :exchange_quantity, nil, :blank
  end

  test "exchange quantity rejects decimal values" do
    assert_invalid_attribute :exchange_quantity, 1.5, :not_an_integer
  end

  test "exchange quantity rejects nonnumeric values" do
    assert_invalid_attribute :exchange_quantity, "not-a-number", :not_a_number
  end

  test "exchange quantity cannot exceed purchase quantity" do
    item = build_cart_item(quantity: 2, exchange_quantity: 3)

    assert_not item.valid?
    assert_includes item.errors[:exchange_quantity], "cannot exceed purchase quantity"
  end

  test "exchange quantity can equal purchase quantity" do
    assert_predicate build_cart_item(quantity: 2, exchange_quantity: 2), :valid?
  end

  # Scoped uniqueness

  test "duplicate product in the same cart is rejected" do
    create_cart_item
    duplicate = build_cart_item

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:product_id, :taken)
  end

  test "same product can be added to different carts" do
    create_cart_item

    assert_predicate build_cart_item(cart: Cart.create!), :valid?
  end

  test "different products can be added to the same cart" do
    create_cart_item

    assert_predicate build_cart_item(product: create_product), :valid?
  end

  # Business methods

  test "non exchange quantity subtracts the exchange quantity" do
    assert_equal 3, build_cart_item(quantity: 5, exchange_quantity: 2).non_exchange_quantity
  end

  test "non exchange quantity is zero when all purchases are exchanged" do
    assert_equal 0, build_cart_item(quantity: 2, exchange_quantity: 2).non_exchange_quantity
  end

  test "non exchange quantity equals the purchase quantity without exchange" do
    assert_equal 2, build_cart_item(quantity: 2, exchange_quantity: 0).non_exchange_quantity
  end

  test "exchange predicate is true for a positive exchange quantity" do
    assert_predicate build_cart_item(exchange_quantity: 1), :exchange?
  end

  test "exchange predicate is false for zero exchange quantity" do
    assert_not build_cart_item(exchange_quantity: 0).exchange?
  end

  # Deletion behavior

  test "destroying a cart removes its items and preserves their products" do
    first = create_cart_item
    second = create_cart_item(product: create_product)
    unrelated = create_cart_item(cart: Cart.create!)

    @cart.destroy!

    assert_not Cart.exists?(@cart.id)
    assert_not CartItem.exists?(first.id)
    assert_not CartItem.exists?(second.id)
    assert CartItem.exists?(unrelated.id)
    assert Product.exists?(first.product_id)
    assert Product.exists?(second.product_id)
  end

  test "destroying a cart item preserves its cart and product" do
    item = create_cart_item

    item.destroy!

    assert_not CartItem.exists?(item.id)
    assert Cart.exists?(@cart.id)
    assert Product.exists?(@product.id)
  end

  test "cart items restrict product destruction and are preserved" do
    item = create_cart_item

    assert_nil @product.reload.inventory
    assert_not @product.destroy
    assert @product.errors.of_kind?(:base, :"restrict_dependent_destroy.has_many")
    assert Product.exists?(@product.id)
    assert_equal @product.id, item.reload.product_id
  end

  # PostgreSQL constraints

  test "database rejects zero purchase quantity" do
    assert_named_check_violation "cart_items_quantity_check", quantity: 0
  end

  test "database rejects negative purchase quantity" do
    CartItem.with_connection do |connection|
      check = connection.check_constraints(:cart_items).find { |constraint| constraint.name == "cart_items_quantity_check" }
      assert check, "Expected the named purchase quantity check"

      # A negative quantity also violates the exchange limit on any otherwise valid row.
      # Evaluate the stored purchase check on its own before testing the actual insert.
      assert_equal false, connection.select_value(<<~SQL)
        SELECT (#{check.expression}) FROM (VALUES (-1)) AS candidate(quantity)
      SQL
    end

    result = assert_database_violation(ActiveRecord::StatementInvalid, PG::CheckViolation, quantity: -1)
    assert_includes %w[cart_items_quantity_check cart_items_exchange_quantity_limit_check], constraint_name(result)
  end

  test "database rejects negative exchange quantity" do
    assert_named_check_violation "cart_items_exchange_quantity_check", exchange_quantity: -1
  end

  test "database rejects exchange quantity above purchase quantity" do
    assert_named_check_violation "cart_items_exchange_quantity_limit_check", quantity: 2, exchange_quantity: 3
  end

  test "database rejects a duplicate cart and product combination" do
    create_cart_item
    result = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation)

    assert_equal "index_cart_items_on_cart_id_and_product_id", constraint_name(result)
  end

  test "database rejects each null required column" do
    %i[cart_id product_id quantity exchange_quantity].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database rejects a nonexistent cart id" do
    assert_foreign_key_violation :cart_id, Cart
  end

  test "database rejects a nonexistent product id" do
    assert_foreign_key_violation :product_id, Product
  end

  private

  def create_product
    suffix = SecureRandom.hex(8)
    Product.create!(
      category: @category,
      brand: @brand,
      name: "Cart Item Battery #{suffix}",
      sku: "CART-#{suffix}",
      capacity_ah: 150,
      mrp: 12_500,
      selling_price: 11_000
    )
  end

  def build_cart_item(attributes = {})
    CartItem.new({ cart: @cart, product: @product, quantity: 2, exchange_quantity: 0 }.merge(attributes))
  end

  def create_cart_item(attributes = {})
    build_cart_item(attributes).tap(&:save!)
  end

  def assert_invalid_attribute(attribute, value, error)
    item = build_cart_item(attribute => value)

    assert_not item.valid?
    assert item.errors.of_kind?(attribute, error), "Expected #{attribute} to have a #{error} error"
  end

  def assert_named_check_violation(expected_constraint, **attributes)
    result = assert_database_violation(ActiveRecord::StatementInvalid, PG::CheckViolation, **attributes)

    assert_equal expected_constraint, constraint_name(result)
  end

  def assert_foreign_key_violation(column, parent)
    missing_id = parent.maximum(:id) + 1
    foreign_key = CartItem.with_connection do |connection|
      connection.foreign_keys(:cart_items).find { |key| key.column == column.to_s && key.to_table == parent.table_name }
    end
    assert foreign_key, "Expected #{column} to reference #{parent.table_name}"

    result = assert_database_violation(ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, column => missing_id)
    assert_equal foreign_key.name, constraint_name(result)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = { cart_id: @cart.id, product_id: @product.id, quantity: 2, exchange_quantity: 0 }.merge(attributes)

    error = assert_raises(rails_class) do
      CartItem.transaction(requires_new: true) { CartItem.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "cart_items", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
