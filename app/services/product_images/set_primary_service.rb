module ProductImages
  class SetPrimaryService
    def initialize(product:, product_image_id:)
      @product = product
      @product_image_id = product_image_id
    end

    def call
      @product.with_lock do
        product_image = @product.product_images.find(
          @product_image_id
        )

        unless product_image.is_primary?
          @product.product_images
                  .where(is_primary: true)
                  .update_all(
                    is_primary: false,
                    updated_at: Time.current
                  )

          product_image.update!(is_primary: true)
        end

        product_image
      end
    end
  end
end
