class CartItem < ApplicationRecord
  belongs_to :cart
  belongs_to :product

  validates :product_id, uniqueness: { scope: :cart_id }

  validates :quantity,presence: true,numericality: {  only_integer: true,  greater_than: 0}

  validates :exchange_quantity,presence: true,numericality: {  only_integer: true,  greater_than_or_equal_to: 0}

  validate :exchange_quantity_within_quantity

  def non_exchange_quantity
    quantity - exchange_quantity
  end

  def exchange?
    exchange_quantity.positive?
  end

  private

  def exchange_quantity_within_quantity
    return unless quantity.is_a?(Numeric) &&
                  exchange_quantity.is_a?(Numeric)

    if exchange_quantity > quantity
      errors.add(
        :exchange_quantity,
        "cannot exceed purchase quantity"
      )
    end
  end
end
