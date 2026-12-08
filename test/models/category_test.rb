require "test_helper"

class CategoryTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    slug_suffix = SecureRandom.hex(6)
    @automotive_category = Category.create!(
      name: "Automotive Batteries",
      slug: "automotive-batteries-#{slug_suffix}",
      description: "Batteries for cars and commercial vehicles"
    )
    @inverter_category = Category.create!(
      name: "Inverter Batteries",
      slug: "inverter-batteries-#{slug_suffix}",
      description: "Batteries for home and office backup systems",
      is_active: false
    )
    @solar_category = Category.create!(
      name: "Solar Batteries",
      slug: "solar-batteries-#{slug_suffix}"
    )
    @category = Category.new(
      name: "Bike Batteries",
      description: "Batteries for two-wheelers"
    )
  end

  test "category with valid attributes is valid" do
    assert_predicate @category, :valid?
  end

  test "name is required" do
    @category.name = "   "

    assert_not @category.valid?
    assert @category.errors.of_kind?(:name, :blank)
  end

  test "description is optional" do
    @category.description = nil

    assert_predicate @category, :valid?
  end

  test "slug is generated automatically from name" do
    @category.valid?

    assert_equal "bike-batteries", @category.slug
  end

  test "custom slug is preserved" do
    @category.slug = "two-wheeler-batteries"
    @category.valid?

    assert_equal "two-wheeler-batteries", @category.slug
  end

  test "name is normalized" do
    @category.name = "  Bike Batteries  "

    assert_equal "Bike Batteries", @category.name
  end

  test "description is normalized" do
    @category.description = "  Batteries for two-wheelers  "
    assert_equal "Batteries for two-wheelers", @category.description

    @category.description = "   "
    assert_nil @category.description
  end

  test "slug is normalized" do
    @category.slug = "  TWO-WHEELER-BATTERIES  "

    assert_equal "two-wheeler-batteries", @category.slug
  end

  test "duplicate slug is rejected" do
    @category.slug = @automotive_category.slug

    assert_not @category.valid?
    assert @category.errors.of_kind?(:slug, :taken)
  end

  test "invalid slug formats are rejected" do
    ["-batteries", "batteries-", "bike--batteries", "bike_batteries", "bike batteries"].each do |slug|
      @category.slug = slug

      assert_not @category.valid?, "#{slug.inspect} should be invalid"
      assert @category.errors.of_kind?(:slug, :invalid)
    end
  end

  test "new category defaults to active" do
    assert_equal true, Category.new.is_active
  end

  test "inactive category is valid" do
    @category.is_active = false

    assert_predicate @category, :valid?
  end

  test "nil active status is rejected" do
    @category.is_active = nil

    assert_not @category.valid?
    assert @category.errors.of_kind?(:is_active, :inclusion)
  end

  test "existing slug is preserved after name update" do
    @category.save!
    original_slug = @category.slug

    @category.update!(name: "Motorcycle Batteries")

    assert_equal original_slug, @category.reload.slug
  end

  test "active scope returns only active categories" do
    categories = Category.where(id: test_category_ids)

    assert_equal [@automotive_category.id, @solar_category.id].sort,
      categories.active.ids.sort
  end

  test "inactive scope returns only inactive categories" do
    categories = Category.where(id: test_category_ids)

    assert_equal [@inverter_category.id], categories.inactive.ids
  end

  test "alphabetical scope sorts categories by name" do
    expected_names = ["Automotive Batteries", "Inverter Batteries", "Solar Batteries"]
    categories = Category.where(id: test_category_ids)

    assert_equal expected_names, categories.alphabetical.pluck(:name)
  end

  test "database unique index rejects duplicate slugs" do
    duplicate = @automotive_category.dup
    duplicate.name = "Duplicate Automotive Category"

    error = assert_raises(ActiveRecord::RecordNotUnique) do
      Category.transaction(requires_new: true) do
        duplicate.save!(validate: false)
      end
    end

    assert_equal "index_categories_on_slug",
      error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  private

  def test_category_ids
    [@automotive_category.id, @inverter_category.id, @solar_category.id]
  end
end
