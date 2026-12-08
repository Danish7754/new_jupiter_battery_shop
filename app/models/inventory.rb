class Inventory < ApplicationRecord
  belongs_to :product
  has_many :stock_movements, dependent: :restrict_with_error

  validates :product_id, uniqueness: true

  validates :quantity,
            :reserved_quantity,
            :low_stock_threshold,
            presence: true,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            }

  validate :reserved_quantity_within_quantity

  def available_quantity
    quantity - reserved_quantity
  end

  def in_stock?
    available_quantity.positive?
  end

  def out_of_stock?
    available_quantity.zero?
  end

  def low_stock?
    in_stock? && available_quantity <= low_stock_threshold
  end

  private

  def reserved_quantity_within_quantity
    return unless quantity.is_a?(Numeric) &&
                  reserved_quantity.is_a?(Numeric)

    if reserved_quantity > quantity
      errors.add(:reserved_quantity, "cannot exceed total quantity")
    end
  end
end
