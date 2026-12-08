class ProductImage < ApplicationRecord
  ALLOWED_CONTENT_TYPES = %w[
    image/jpeg
    image/png
    image/webp
  ].freeze

  MAX_IMAGE_SIZE = 5.megabytes

  belongs_to :product

  has_one_attached :image

  validates :position,
            numericality: {
              only_integer: true,
              greater_than: 0
            }

  validates :is_primary,
            inclusion: { in: [true, false] }

  validates :is_primary,
            uniqueness: {
              scope: :product_id,
              message: "image already exists for this product"
            },
            if: :is_primary?

  validate :validate_image

  scope :ordered, -> {
    order(position: :asc, id: :asc)
  }

  scope :primary, -> {
    where(is_primary: true)
  }

  scope :secondary, -> {
    where(is_primary: false)
  }

  private

  def validate_image
    unless image.attached?
      errors.add(:image, "must be attached")
      return
    end

    unless ALLOWED_CONTENT_TYPES.include?(image.blob.content_type)
      errors.add(:image, "must be JPEG, PNG or WebP")
    end

    if image.blob.byte_size > MAX_IMAGE_SIZE
      errors.add(:image, "must be 5 MB or smaller")
    end
  end
end

