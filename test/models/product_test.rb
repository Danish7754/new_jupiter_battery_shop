require "test_helper"
require "bigdecimal"

class ProductTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @suffix = SecureRandom.hex(6)
    @category = Category.create!(name: "Automotive Batteries #{@suffix}", slug: "automotive-batteries-#{@suffix}")
    @brand = Brand.create!(name: "Jupiter Power #{@suffix}", slug: "jupiter-power-#{@suffix}")
    @product = build_product
  end

  # Section 1 - Associations

  test "product belongs to category" do
    assert_equal :belongs_to, Product.reflect_on_association(:category).macro
    assert_equal @category, @product.category
  end

  test "product belongs to brand" do
    assert_equal :belongs_to, Product.reflect_on_association(:brand).macro
    assert_equal @brand, @product.brand
  end

  test "category has many products" do
    @product.save!
    assert_equal :has_many, Category.reflect_on_association(:products).macro
    assert_includes @category.products, @product
  end

  test "brand has many products" do
    @product.save!
    assert_equal :has_many, Brand.reflect_on_association(:products).macro
    assert_includes @brand.products, @product
  end

  test "category and brand associations are mandatory" do
    @product.category = nil
    assert_not @product.valid?
    assert @product.errors.of_kind?(:category, :blank)

    @product.category = @category
    @product.brand = nil
    assert_not @product.valid?
    assert @product.errors.of_kind?(:brand, :blank)
  end

  # Section 2 - Model validations

  test "product with valid attributes is valid" do
    assert_predicate @product, :valid?
  end

  test "name is required" do
    @product.name = "   "
    assert_not @product.valid?
    assert @product.errors.of_kind?(:name, :blank)
  end

  test "sku is required" do
    @product.sku = "   "
    assert_not @product.valid?
    assert @product.errors.of_kind?(:sku, :blank)
  end

  test "duplicate sku is rejected" do
    @product.save!
    duplicate = build_product(sku: @product.sku)
    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:sku, :taken)
  end

  test "duplicate slug is rejected" do
    @product.save!
    duplicate = build_product(slug: @product.slug)
    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:slug, :taken)
  end

  test "capacity must be positive" do
    [ BigDecimal("0"), BigDecimal("-0.01") ].each do |capacity|
      product = build_product(capacity_ah: capacity)
      assert_not product.valid?, "#{capacity.to_s("F")} Ah should be invalid"
      assert product.errors.of_kind?(:capacity_ah, :greater_than)
    end
  end

  test "voltage must be positive when supplied" do
    [ BigDecimal("0"), BigDecimal("-0.01") ].each do |voltage|
      product = build_product(voltage: voltage)
      assert_not product.valid?, "#{voltage.to_s("F")} volts should be invalid"
      assert product.errors.of_kind?(:voltage, :greater_than)
    end
  end

  test "nil voltage is allowed" do
    @product.voltage = nil
    assert_predicate @product, :valid?
  end

  test "mrp selling price and exchange discount cannot be negative" do
    %i[mrp selling_price exchange_discount].each do |attribute|
      product = build_product(attribute => BigDecimal("-0.01"))
      assert_not product.valid?, "#{attribute} should reject a negative value"
      assert product.errors.of_kind?(attribute, :greater_than_or_equal_to)
    end
  end

  test "selling price cannot exceed mrp" do
    @product.mrp = BigDecimal("1000")
    @product.selling_price = BigDecimal("1000.01")
    assert_not @product.valid?
    assert_includes @product.errors[:selling_price], "cannot exceed MRP"
  end

  test "exchange discount cannot exceed selling price" do
    @product.selling_price = BigDecimal("500")
    @product.exchange_discount = BigDecimal("500.01")
    assert_not @product.valid?
    assert_includes @product.errors[:exchange_discount], "cannot exceed selling price"
  end

  test "warranty months must be a nonnegative integer when supplied" do
    negative_warranty = build_product(warranty_months: -1)
    fractional_warranty = build_product(warranty_months: 12.5)
    assert_not negative_warranty.valid?
    assert negative_warranty.errors.of_kind?(:warranty_months, :greater_than_or_equal_to)
    assert_not fractional_warranty.valid?
    assert fractional_warranty.errors.of_kind?(:warranty_months, :not_an_integer)
  end

  test "boolean fields cannot be nil" do
    %i[is_active exchange_available].each do |attribute|
      product = build_product(attribute => nil)
      assert_not product.valid?, "#{attribute} should reject nil"
      assert product.errors.of_kind?(attribute, :inclusion)
    end
  end

  test "specifications must be a Ruby Hash" do
    @product.specifications = [ "not", "a", "hash" ]
    assert_not @product.valid?
    assert_includes @product.errors[:specifications], "must be a JSON object"

    @product.specifications = { "technology" => "AGM" }
    assert_predicate @product, :valid?
  end

  # Section 3 - Normalization and callbacks

  test "product text fields are normalized using strip and presence" do
    product = build_product(
      name: "  Jupiter Max  ", model_number: "  JM-150  ",
      description: "  Long-life battery  ", battery_type: "  Tubular  ",
      warranty_details: "  36 months replacement  "
    )
    assert_equal "Jupiter Max", product.name
    assert_equal "JM-150", product.model_number
    assert_equal "Long-life battery", product.description
    assert_equal "Tubular", product.battery_type
    assert_equal "36 months replacement", product.warranty_details

    %i[model_number description battery_type warranty_details].each do |attribute|
      product.public_send("#{attribute}=", "   ")
      assert_nil product.public_send(attribute)
    end
  end

  test "sku is normalized to uppercase" do
    @product.sku = "  jp-150-ah  "
    assert_equal "JP-150-AH", @product.sku
  end

  test "slug is normalized to lowercase" do
    @product.slug = "  JUPITER-MAX-150  "
    assert_equal "jupiter-max-150", @product.slug
  end

  test "slug is generated automatically and invalid explicit formats are rejected" do
    generated = build_product(name: "Jupiter Max 150 #{@suffix}", slug: nil)
    generated.valid?
    assert_equal "jupiter-max-150-#{@suffix}", generated.slug

    [ "-battery", "battery-", "jupiter--battery", "jupiter_battery", "jupiter battery" ].each do |slug|
      product = build_product(slug: slug)
      assert_not product.valid?, "#{slug.inspect} should be invalid"
      assert product.errors.of_kind?(:slug, :invalid)
    end
  end

  test "existing and explicitly supplied valid slugs are preserved" do
    explicit = build_product(slug: "custom-product-#{@suffix}")
    assert_predicate explicit, :valid?
    assert_equal "custom-product-#{@suffix}", explicit.slug
    explicit.save!
    explicit.update!(name: "Renamed Product #{@suffix}")
    assert_equal "custom-product-#{@suffix}", explicit.reload.slug
  end

  # Section 4 - Pricing calculations

  test "discount amount is calculated with decimals" do
    @product.mrp = BigDecimal("12500.50")
    @product.selling_price = BigDecimal("10999.25")
    assert_equal BigDecimal("1501.25"), @product.discount_amount
  end

  test "discount percentage is rounded to two decimal places" do
    @product.mrp = BigDecimal("999")
    @product.selling_price = BigDecimal("750")
    assert_equal BigDecimal("24.92"), @product.discount_percentage
  end

  test "discount percentage protects against division by zero" do
    @product.mrp = BigDecimal("0")
    @product.selling_price = BigDecimal("0")
    assert_equal BigDecimal("0"), @product.discount_percentage
  end

  test "price after exchange subtracts the exchange discount" do
    @product.selling_price = BigDecimal("10000.75")
    @product.exchange_discount = BigDecimal("1250.25")
    @product.exchange_available = true
    assert_equal BigDecimal("8750.50"), @product.price_after_exchange
  end

  test "exchange-disabled product returns normal selling price" do
    @product.selling_price = BigDecimal("10000.75")
    @product.exchange_discount = BigDecimal("1250.25")
    @product.exchange_available = false
    assert_equal BigDecimal("10000.75"), @product.price_after_exchange
  end

  # Section 5 - Scopes and catalog visibility

  test "active scope returns only active products" do
    matching = create_product(is_active: true)
    nonmatching = create_product(is_active: false)
    products = Product.where(id: [ matching.id, nonmatching.id ])
    assert_equal [ matching.id ], products.active.ids
  end

  test "inactive scope returns only inactive products" do
    matching = create_product(is_active: false)
    nonmatching = create_product(is_active: true)
    products = Product.where(id: [ matching.id, nonmatching.id ])
    assert_equal [ matching.id ], products.inactive.ids
  end

  test "exchange eligible scope returns only eligible products" do
    matching = create_product(exchange_available: true)
    nonmatching = create_product(exchange_available: false)
    products = Product.where(id: [ matching.id, nonmatching.id ])
    assert_equal [ matching.id ], products.exchange_eligible.ids
  end

  test "by category filters matching products" do
    other = Category.create!(name: "Inverter #{@suffix}", slug: "inverter-#{@suffix}")
    matching = create_product(category: @category)
    nonmatching = create_product(category: other)
    products = Product.where(id: [ matching.id, nonmatching.id ])
    assert_equal [ matching.id ], products.by_category(@category.id).ids
  end

  test "by brand filters matching products" do
    other = Brand.create!(name: "Atlas #{@suffix}", slug: "atlas-#{@suffix}")
    matching = create_product(brand: @brand)
    nonmatching = create_product(brand: other)
    products = Product.where(id: [ matching.id, nonmatching.id ])
    assert_equal [ matching.id ], products.by_brand(@brand.id).ids
  end

  test "by capacity filters matching products" do
    matching = create_product(capacity_ah: BigDecimal("150"))
    nonmatching = create_product(capacity_ah: BigDecimal("200"))
    products = Product.where(id: [ matching.id, nonmatching.id ])
    assert_equal [ matching.id ], products.by_capacity(BigDecimal("150")).ids
  end

  test "price range filtering includes both boundaries" do
    lower = create_product(mrp: BigDecimal("100"), selling_price: BigDecimal("100"), exchange_discount: 0)
    upper = create_product(mrp: BigDecimal("200"), selling_price: BigDecimal("200"), exchange_discount: 0)
    outside = create_product(mrp: BigDecimal("201"), selling_price: BigDecimal("201"), exchange_discount: 0)
    products = Product.where(id: [ lower.id, upper.id, outside.id ])
    assert_equal [ lower.id, upper.id ].sort,
      products.price_between(BigDecimal("100"), BigDecimal("200")).ids.sort
  end

  test "price low to high sorting uses id ascending as tie breaker" do
    first_tie = create_product(mrp: 100, selling_price: 100, exchange_discount: 0)
    second_tie = create_product(mrp: 100, selling_price: 100, exchange_discount: 0)
    expensive = create_product(mrp: 200, selling_price: 200, exchange_discount: 0)
    products = Product.where(id: [ expensive.id, second_tie.id, first_tie.id ])
    assert_equal [ first_tie.id, second_tie.id, expensive.id ], products.price_low_to_high.ids
  end

  test "price high to low sorting uses id ascending as tie breaker" do
    first_tie = create_product(mrp: 200, selling_price: 200, exchange_discount: 0)
    second_tie = create_product(mrp: 200, selling_price: 200, exchange_discount: 0)
    inexpensive = create_product(mrp: 100, selling_price: 100, exchange_discount: 0)
    products = Product.where(id: [ inexpensive.id, second_tie.id, first_tie.id ])
    assert_equal [ first_tie.id, second_tie.id, inexpensive.id ], products.price_high_to_low.ids
  end

  test "latest first sorting uses id descending as tie breaker" do
    first_tie = create_product
    second_tie = create_product
    older = create_product
    timestamp = Time.current.change(usec: 0)
    first_tie.update_column(:created_at, timestamp)
    second_tie.update_column(:created_at, timestamp)
    older.update_column(:created_at, 1.minute.ago)
    products = Product.where(id: [ older.id, first_tie.id, second_tie.id ])
    assert_equal [ second_tie.id, first_tie.id, older.id ], products.latest_first.ids
  end

  test "catalog visibility requires an active product" do
    product = create_product(is_active: true)
    products = Product.where(id: product.id)
    assert_includes products.catalog_visible, product
    product.update!(is_active: false)
    assert_not_includes products.catalog_visible, product
  end

  test "catalog visibility requires an active category" do
    product = create_product
    products = Product.where(id: product.id)
    assert_includes products.catalog_visible, product
    @category.update!(is_active: false)
    assert_not_includes products.catalog_visible, product
  end

  test "catalog visibility requires an active brand" do
    product = create_product
    products = Product.where(id: product.id)
    assert_includes products.catalog_visible, product
    @brand.update!(is_active: false)
    assert_not_includes products.catalog_visible, product
  end

  # Section 6 - PostgreSQL database constraints

  test "database rejects duplicate sku" do
    existing = create_product
    error = assert_database_error(ActiveRecord::RecordNotUnique, build_product(sku: existing.sku))
    assert_instance_of PG::UniqueViolation, error.cause
    assert_equal "index_products_on_sku", database_constraint_name(error)
  end

  test "database rejects duplicate slug" do
    existing = create_product
    error = assert_database_error(ActiveRecord::RecordNotUnique, build_product(slug: existing.slug))
    assert_instance_of PG::UniqueViolation, error.cause
    assert_equal "index_products_on_slug", database_constraint_name(error)
  end

  test "database rejects nonexistent category foreign key" do
    product = build_product(category_id: Category.maximum(:id).to_i + 10_000)
    error = assert_database_error(ActiveRecord::InvalidForeignKey, product)
    assert_instance_of PG::ForeignKeyViolation, error.cause
  end

  test "database rejects nonexistent brand foreign key" do
    product = build_product(brand_id: Brand.maximum(:id).to_i + 10_000)
    error = assert_database_error(ActiveRecord::InvalidForeignKey, product)
    assert_instance_of PG::ForeignKeyViolation, error.cause
  end

  test "database rejects negative mrp" do
    assert_check_constraint :mrp, BigDecimal("-0.01"), "products_mrp_check"
  end

  test "database rejects negative selling price" do
    product = build_product(selling_price: BigDecimal("-0.01"), exchange_discount: 0)
    error = assert_database_error(ActiveRecord::CheckViolation, product)

    assert_instance_of PG::CheckViolation, error.cause
  end

  test "database rejects negative exchange discount" do
    assert_check_constraint :exchange_discount, BigDecimal("-0.01"), "products_exchange_discount_check"
  end

  test "database rejects selling price above mrp" do
    product = build_product(
      mrp: BigDecimal("100"),
      selling_price: BigDecimal("100.01"),
      exchange_discount: 0
    )
    assert_named_check_violation product, "products_price_comparison_check"
  end

  test "database rejects exchange discount above selling price" do
    product = build_product(selling_price: BigDecimal("100"), exchange_discount: BigDecimal("100.01"))
    assert_named_check_violation product, "products_exchange_limit_check"
  end

  test "database rejects zero or negative capacity" do
    [ BigDecimal("0"), BigDecimal("-0.01") ].each do |capacity|
      assert_named_check_violation build_product(capacity_ah: capacity), "products_capacity_check"
    end
  end

  private

  def build_product(attributes = {})
    unique = SecureRandom.hex(8)
    Product.new({
      category: @category, brand: @brand,
      name: "Jupiter Battery #{unique}", slug: "jupiter-battery-#{unique}", sku: "JP-#{unique}",
      model_number: "JP-150", description: "Maintenance-free automotive battery",
      capacity_ah: BigDecimal("150"), voltage: BigDecimal("12"), battery_type: "Lead Acid",
      mrp: BigDecimal("12500"), selling_price: BigDecimal("11000"),
      exchange_discount: BigDecimal("1000"), exchange_available: true,
      warranty_months: 36, warranty_details: "18 months replacement plus 18 months pro-rata",
      specifications: { "technology" => "AGM" }, is_active: true
    }.merge(attributes))
  end

  def create_product(attributes = {})
    build_product(attributes).tap(&:save!)
  end

  def assert_database_error(error_class, product)
    assert_raises(error_class) do
      Product.transaction(requires_new: true) { product.save!(validate: false) }
    end
  end

  def assert_check_constraint(attribute, value, constraint_name)
    assert_named_check_violation build_product(attribute => value), constraint_name
  end

  def assert_named_check_violation(product, constraint_name)
    error = assert_database_error(ActiveRecord::CheckViolation, product)
    assert_instance_of PG::CheckViolation, error.cause
    assert_equal constraint_name, database_constraint_name(error)
  end

  def database_constraint_name(error)
    error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
