require "test_helper"

class BrandTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @brand = Brand.new(name: "Jupiter Power")
  end

  test "brand with a valid name is valid" do
    assert_predicate @brand, :valid?
  end

  test "name is required" do
    @brand.name = "   "

    assert_not @brand.valid?
    assert @brand.errors.of_kind?(:name, :blank)
  end

  test "slug is generated automatically from name" do
    @brand.valid?

    assert_equal "jupiter-power", @brand.slug
  end

  test "custom slug is preserved" do
    @brand.slug = "jupiter-power-24"

    assert_predicate @brand, :valid?
    assert_equal "jupiter-power-24", @brand.slug
  end

  test "name is normalized" do
    @brand.name = "  Jupiter Power  "

    assert_equal "Jupiter Power", @brand.name
  end

  test "slug is normalized" do
    @brand.slug = "  JUPITER-POWER-24  "

    assert_equal "jupiter-power-24", @brand.slug
  end

  test "duplicate slug is rejected" do
    @brand.save!
    duplicate = Brand.new(name: "Another Brand", slug: @brand.slug)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:slug, :taken)
  end

  test "invalid slug formats are rejected" do
    ["-power", "power-", "jupiter--power", "jupiter_power", "jupiter power"].each do |slug|
      @brand.slug = slug

      assert_not @brand.valid?, "#{slug.inspect} should be invalid"
      assert @brand.errors.of_kind?(:slug, :invalid)
    end
  end

  test "new brand defaults to active" do
    assert_equal true, @brand.is_active
  end

  test "inactive brand is valid" do
    @brand.is_active = false

    assert_predicate @brand, :valid?
  end

  test "nil active status is rejected" do
    @brand.is_active = nil

    assert_not @brand.valid?
    assert @brand.errors.of_kind?(:is_active, :inclusion)
  end

  test "existing slug is preserved after name update" do
    @brand.save!
    original_slug = @brand.slug

    @brand.update!(name: "Jupiter Energy")

    assert_equal original_slug, @brand.reload.slug
  end

  test "active scope returns only active brands" do
    @brand.save!
    inactive_brand = Brand.create!(name: "Atlas Power", is_active: false)
    brands = Brand.where(id: [@brand.id, inactive_brand.id])

    assert_equal [@brand.id], brands.active.ids
  end

  test "inactive scope returns only inactive brands" do
    @brand.save!
    inactive_brand = Brand.create!(name: "Atlas Power", is_active: false)
    brands = Brand.where(id: [@brand.id, inactive_brand.id])

    assert_equal [inactive_brand.id], brands.inactive.ids
  end

  test "alphabetical scope sorts brands by name" do
    @brand.save!
    atlas = Brand.create!(name: "Atlas Power")
    brands = Brand.where(id: [@brand.id, atlas.id])

    assert_equal ["Atlas Power", "Jupiter Power"], brands.alphabetical.pluck(:name)
  end

  test "database unique index rejects duplicate slugs" do
    @brand.save!
    duplicate = Brand.new(name: "Another Brand", slug: @brand.slug)

    error = assert_raises(ActiveRecord::RecordNotUnique) do
      Brand.transaction(requires_new: true) do
        duplicate.save!(validate: false)
      end
    end

    assert_equal "index_brands_on_slug",
      error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
