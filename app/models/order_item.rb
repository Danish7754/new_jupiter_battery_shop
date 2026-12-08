class OrderItem < ApplicationRecord
  belongs_to :order
  belongs_to :product
  has_many :stock_movements, dependent: :restrict_with_error
  has_many :battery_exchanges, dependent: :restrict_with_error
  has_many :reviews, dependent: :restrict_with_error

  validates :product_name, :sku, presence: true

  validates :quantity, presence: true, numericality: {  only_integer: true,  greater_than: 0 }

  validates :exchange_quantity, :warranty_months, presence: true, numericality: {  only_integer: true,  greater_than_or_equal_to: 0 }

  validates :unit_price, :unit_exchange_discount, :total_price, presence: true, numericality: {  greater_than_or_equal_to: 0 }

  validate :monetary_amounts_are_finite
  validate :exchange_quantity_within_quantity
  validate :exchange_discount_within_unit_price
  validate :total_price_matches_calculation

  def gross_price
    quantity * unit_price
  end

  def total_exchange_discount
    exchange_quantity * unit_exchange_discount
  end

  def calculated_total_price
    gross_price - total_exchange_discount
  end

  def non_exchange_quantity
    quantity - exchange_quantity
  end

  def exchange?
    exchange_quantity.to_i.positive?
  end

  private

  def monetary_amounts_are_finite
    %i[unit_price unit_exchange_discount total_price].each do |attribute|
      value = public_send(attribute)

      next if value.nil?
      next if value.respond_to?(:finite?) && value.finite?

      errors.add(attribute, "must be a finite number")
    end
  end

  def exchange_quantity_within_quantity
    return unless quantity.is_a?(Integer) && exchange_quantity.is_a?(Integer)

    if exchange_quantity > quantity
      errors.add(:exchange_quantity, "cannot exceed quantity")
    end
  end

  def exchange_discount_within_unit_price
    return unless valid_monetary_value?(unit_price) &&
                  valid_monetary_value?(unit_exchange_discount)

    if unit_exchange_discount > unit_price
      errors.add(:unit_exchange_discount, "cannot exceed unit price")
    end
  end

  def total_price_matches_calculation
    return unless quantity.is_a?(Integer) &&
                  exchange_quantity.is_a?(Integer) &&
                  valid_monetary_value?(unit_price) &&
                  valid_monetary_value?(unit_exchange_discount) &&
                  valid_monetary_value?(total_price)

    if total_price != calculated_total_price
      errors.add(:total_price, "does not match calculated total")
    end
  end

  def valid_monetary_value?(value)
    value.is_a?(Numeric) && value.finite?
  end
end
