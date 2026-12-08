require "test_helper"
require_relative "../../support/product_image_test_data"

class ProductImages::SetPrimaryServiceTest < ActiveSupport::TestCase
  include ProductImageTestData
  self.fixture_table_names = []

  setup do
    @product = create_product
    @selected = create_image(position: 2)
  end

  test "sets a primary image when none exists" do
    assert_empty @product.product_images.where(is_primary: true)

    set_primary

    assert_predicate @selected.reload, :is_primary?
  end

  test "switches primary status to the selected image" do
    previous = create_image(is_primary: true)

    set_primary

    assert_not previous.reload.is_primary?
    assert_predicate @selected.reload, :is_primary?
    assert_equal [ @selected.id ], @product.product_images.where(is_primary: true).ids
  end

  test "returns the selected product image" do
    result = set_primary

    assert_instance_of ProductImage, result
    assert_equal @selected, result
    assert_predicate result, :is_primary?
  end

  test "selecting the primary image leaves its timestamp intact" do
    @selected.update!(is_primary: true)
    updated_at = @selected.reload.updated_at

    travel 1.minute do
      set_primary
    end

    assert_predicate @selected.reload, :is_primary?
    assert_equal updated_at, @selected.updated_at
  end

  test "rejects a nonexistent image id" do
    missing_id = ProductImage.maximum(:id) + 1

    assert_raises(ActiveRecord::RecordNotFound) { set_primary(missing_id) }
    assert_not @selected.reload.is_primary?
  end

  test "rejects an image from another product" do
    other = create_image(product: create_product)

    assert_raises(ActiveRecord::RecordNotFound) { set_primary(other.id) }
    assert_not other.reload.is_primary?
    assert_not @selected.reload.is_primary?
  end

  test "switching primary preserves another product's primary image" do
    previous = create_image(is_primary: true)
    other_primary = create_image(product: create_product, is_primary: true)
    original_timestamp = other_primary.reload.updated_at

    set_primary

    assert_not previous.reload.is_primary?
    assert_predicate @selected.reload, :is_primary?
    assert_predicate other_primary.reload, :is_primary?
    assert_equal original_timestamp, other_primary.updated_at
  end

  test "validation failure rolls back the switch at the enclosing savepoint" do
    previous = create_image(is_primary: true)
    previous_timestamp = previous.reload.updated_at
    invalid = ProductImage.new(product: @product, position: 3)
    invalid.save!(validate: false)

    error = assert_raises(ActiveRecord::RecordInvalid) do
      ProductImage.transaction(requires_new: true) do
        begin
          set_primary(invalid.id)
        rescue ActiveRecord::RecordInvalid
          # The service joins this transaction. Inspect the write before the savepoint rolls back.
          assert_not previous.reload.is_primary?
          assert_not invalid.reload.is_primary?
          raise
        end
      end
    end

    assert_equal invalid, error.record
    assert_includes error.record.errors[:image], "must be attached"
    assert_predicate previous.reload, :is_primary?
    assert_equal previous_timestamp, previous.updated_at
    assert_not invalid.reload.is_primary?
  end

  test "switching primary preserves image positions" do
    previous = create_image(position: 7, is_primary: true)
    secondary = create_image(position: 4)
    expected_positions = { @selected.id => 2, previous.id => 7, secondary.id => 4 }

    set_primary

    assert_equal expected_positions, @product.product_images.pluck(:id, :position).to_h
  end

  test "switching primary preserves attachment and blob associations" do
    previous = create_image(is_primary: true)
    images = [ previous, @selected ]
    original_associations = images.map { |image| attachment_identity(image) }

    set_primary

    assert_equal original_associations, images.map { |image| attachment_identity(image.reload) }
  end

  private

  def set_primary(image_id = @selected.id)
    ProductImages::SetPrimaryService.new(product: @product, product_image_id: image_id).call
  end

  def attachment_identity(image)
    [ image.image.attachment.id, image.image.blob.id, image.image.blob.key ]
  end
end
