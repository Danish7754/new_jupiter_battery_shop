require "test_helper"
require_relative "../support/product_image_test_data"
require "zlib"

class ProductImageTest < ActiveSupport::TestCase
  include ProductImageTestData
  self.fixture_table_names = []

  setup { @product = create_product }

  # Associations and defaults

  test "product image belongs to product" do
    image = create_image

    assert_equal :belongs_to, ProductImage.reflect_on_association(:product).macro
    assert_equal @product, image.reload.product
  end

  test "product has many product images" do
    first = create_image
    second = create_image
    other = create_image(product: create_product)

    assert_equal :has_many, Product.reflect_on_association(:product_images).macro
    assert_equal [ first.id, second.id ].sort, @product.product_images.ids.sort
    assert_not_includes @product.product_images, other
  end

  test "product image has one Active Storage attachment" do
    image = create_image.reload

    assert_equal :test, Rails.application.config.active_storage.service
    assert_equal :test, ActiveStorage::Blob.service.name
    assert_equal :has_one_attached, ProductImage.reflect_on_attachment(:image).macro
    assert_predicate image.image, :attached?
    assert_equal "test", image.image.blob.service_name
    assert_equal file_fixture("battery.png").binread, image.image.download
  end

  test "position defaults to one" do
    assert_equal 1, ProductImage.new.position
  end

  test "primary defaults to false" do
    assert_equal false, ProductImage.new.is_primary
  end

  # Model validations

  test "product image with a product and valid attachment is valid" do
    assert_predicate build_image, :valid?
  end

  test "product association is required" do
    image = build_image(product: nil)

    assert_not image.valid?
    assert image.errors.of_kind?(:product, :blank)
  end

  test "position must be a positive integer" do
    image = build_image(position: 2)
    assert_predicate image, :valid?

    { 0 => :greater_than, -1 => :greater_than, "1.5" => :not_an_integer, nil => :not_a_number }.each do |value, error|
      image.position = value
      assert_not image.valid?, "Position #{value.inspect} should be invalid"
      assert image.errors.of_kind?(:position, error)
    end
  end

  test "primary cannot be nil" do
    image = build_image(is_primary: nil)

    assert_not image.valid?
    assert image.errors.of_kind?(:is_primary, :inclusion)
  end

  test "same product can have multiple secondary images" do
    first = create_image
    second = create_image

    assert_equal [ first.id, second.id ].sort, @product.product_images.where(is_primary: false).ids.sort
  end

  test "primary uniqueness is enforced per product" do
    create_image(is_primary: true)
    duplicate = build_image(is_primary: true)
    other_product = create_product
    other_primary = create_image(product: other_product, is_primary: true)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:is_primary, :taken)
    assert_predicate other_primary.reload, :is_primary?
  end

  # Attachment validations

  test "missing attachment is rejected" do
    image = ProductImage.new(product: @product)

    assert_not image.valid?
    assert_includes image.errors[:image], "must be attached"
  end

  test "jpeg attachment is accepted" do
    assert_accepted_image "battery.jpg", "image/jpeg"
  end

  test "png attachment is accepted" do
    assert_accepted_image "battery.png", "image/png"
  end

  test "webp attachment is accepted" do
    assert_accepted_image "battery.webp", "image/webp"
  end

  test "gif attachment is rejected" do
    image = build_image(fixture: "battery.gif")

    assert_equal "image/gif", image.image.blob.content_type
    assert_not image.valid?
    assert_includes image.errors[:image], "must be JPEG, PNG or WebP"
  end

  test "plain text attachment is rejected" do
    blob = StringIO.open("Plain text battery notes.\n") { |io| upload_image(io, filename: "notes.txt") }
    image = ProductImage.new(product: @product, image: blob)

    assert_equal "text/plain", blob.content_type
    assert_not image.valid?
    assert_includes image.errors[:image], "must be JPEG, PNG or WebP"
  end

  test "an actual oversized PNG upload is rejected by the model" do
    png = file_fixture("battery.png").binread
    # Insert a valid ancillary text chunk immediately before the final IEND chunk.
    data = "Comment\0".b + ("x" * 6.megabytes)
    chunk = "tEXt".b + data
    padded_png = png[0...-12] + [ data.bytesize ].pack("N") + chunk + [ Zlib.crc32(chunk) ].pack("N") + png[-12, 12]
    blob = StringIO.open(padded_png) { |io| upload_image(io, filename: "oversized.png") }
    image = ProductImage.new(product: @product, image: blob)

    assert_equal "image/png", blob.content_type
    assert_operator blob.byte_size, :>, 5.megabytes
    assert_not image.valid?
    assert_includes image.errors[:image], "must be 5 MB or smaller"
  end

  test "image size metadata of exactly five megabytes is accepted" do
    image = image_with_size_metadata(5.megabytes)

    assert_predicate image, :valid?
  end

  test "image size metadata one byte over five megabytes is rejected" do
    image = image_with_size_metadata(5.megabytes + 1)

    assert_not image.valid?
    assert_includes image.errors[:image], "must be 5 MB or smaller"
  end

  # Scopes

  test "ordered scope sorts by position ascending" do
    last = create_image(position: 3)
    first = create_image(position: 1)
    middle = create_image(position: 2)

    assert_equal [ first.id, middle.id, last.id ], @product.product_images.ordered.ids
  end

  test "ordered scope breaks position ties by ascending id" do
    first = create_image(position: 2)
    second = create_image(position: 2)
    ordered = @product.product_images.ordered

    assert_equal [ first.id, second.id ], ordered.ids
    assert_match(/ORDER BY "product_images"\."position" ASC, "product_images"\."id" ASC/, ordered.to_sql)
  end

  test "primary scope returns only primary images" do
    primary = create_image(is_primary: true)
    create_image(is_primary: false)

    assert_equal [ primary.id ], @product.product_images.primary.ids
  end

  test "secondary scope returns only secondary images" do
    create_image(is_primary: true)
    secondary = create_image(is_primary: false)

    assert_equal [ secondary.id ], @product.product_images.secondary.ids
  end

  # PostgreSQL constraints

  test "database rejects a nonexistent product" do
    error = assert_database_violation(ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation,
      product_id: Product.maximum(:id) + 1)

    assert_equal "fk_rails_1c991d3be6", error.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database rejects null product id" do
    assert_not_null_violation :product_id
  end

  test "database rejects zero and negative positions" do
    [ 0, -1 ].each do |position|
      error = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, position: position)

      assert_equal "product_images_position_check", error.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    end
  end

  test "database rejects null position" do
    assert_not_null_violation :position
  end

  test "database rejects null primary flag" do
    assert_not_null_violation :is_primary
  end

  test "database unique index rejects duplicate primary images for one product" do
    create_image(is_primary: true)
    error = assert_database_violation(ActiveRecord::RecordNotUnique, PG::UniqueViolation, is_primary: true)

    assert_equal "index_product_images_on_primary_product", error.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  private

  def assert_accepted_image(fixture, expected_type)
    image = create_image(fixture: fixture).reload

    assert_equal expected_type, image.image.blob.content_type
    assert_equal file_fixture(fixture).binread, image.image.download
  end

  def image_with_size_metadata(size)
    # Only the in-memory metadata changes. The small uploaded PNG remains intact.
    build_image.tap { |image| image.image.blob.byte_size = size }
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = { product_id: @product.id, position: 1, is_primary: false }.merge(attributes)
    error = assert_raises(rails_class) do
      ProductImage.transaction(requires_new: true) { ProductImage.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    assert_equal "product_images", error.cause.result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    error.cause.result
  end

  def assert_not_null_violation(column)
    error = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

    assert_equal column.to_s, error.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
  end
end
