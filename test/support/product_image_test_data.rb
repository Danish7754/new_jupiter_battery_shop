module ProductImageTestData
  def self.included(test_class)
    test_class.teardown do
      (@uploaded_image_keys || []).each do |key|
        ActiveStorage::Blob.services.fetch(:test).delete(key)
      end
    end
  end

  private

  def create_product
    suffix = SecureRandom.hex(8)
    Product.create!(
      category: Category.create!(name: "Battery Category #{suffix}"),
      brand: Brand.create!(name: "Battery Brand #{suffix}"),
      name: "Test Battery #{suffix}", sku: "IMAGE-#{suffix}",
      capacity_ah: 150, mrp: 1000, selling_price: 900
    )
  end

  def build_image(product: @product, fixture: "battery.png", **attributes)
    path = file_fixture(fixture)
    blob = File.open(path, "rb") { |io| upload_image(io, filename: path.basename.to_s) }
    ProductImage.new(product: product, image: blob, **attributes)
  end

  def create_image(**attributes)
    build_image(**attributes).tap(&:save!)
  end

  def upload_image(io, filename:)
    key = ActiveStorage::Blob.generate_unique_secure_token
    (@uploaded_image_keys ||= []) << key
    ActiveStorage::Blob.create_and_upload!(io: io, filename: filename, key: key, service_name: :test)
  end
end
