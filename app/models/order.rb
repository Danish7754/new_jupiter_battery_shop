class Order < ApplicationRecord
  belongs_to :user
  belongs_to :address, optional: true
  belongs_to :service_area, optional: true
  has_many :order_items, dependent: :restrict_with_error
  has_many :payments, dependent: :restrict_with_error
  has_many :notifications, dependent: :restrict_with_error
  enum :fulfillment_type, {
    delivery: "delivery",
    pickup: "pickup"
  }, validate: true

  enum :payment_method, {
    cod: "cod",
    online: "online"
  }, validate: true

  validates :order_number,
            presence: true,
            uniqueness: true

  validates :payment_status, :order_status, presence: true

  validates :subtotal, :exchange_discount, :delivery_charge, :total_amount, presence: true, numericality: {  greater_than_or_equal_to: 0 }

  validate :monetary_amounts_are_finite
  validate :exchange_discount_within_subtotal
  validate :total_amount_matches_calculation
  validate :pickup_delivery_charge_is_zero
  validate :address_belongs_to_customer

  def calculated_total
    subtotal - exchange_discount + delivery_charge
  end

  private

  def monetary_amounts_are_finite
    %i[subtotal exchange_discount delivery_charge total_amount].each do |attribute|
      value = public_send(attribute)

      next if value.nil?
      next if value.respond_to?(:finite?) && value.finite?

      errors.add(attribute, "must be a finite number")
    end
  end

  def exchange_discount_within_subtotal
    return unless valid_monetary_value?(subtotal) &&
                  valid_monetary_value?(exchange_discount)

    if exchange_discount > subtotal
      errors.add(:exchange_discount, "cannot exceed subtotal")
    end
  end

  def total_amount_matches_calculation
    return unless valid_monetary_value?(subtotal) &&
                  valid_monetary_value?(exchange_discount) &&
                  valid_monetary_value?(delivery_charge) &&
                  valid_monetary_value?(total_amount)

    if total_amount != calculated_total
      errors.add(:total_amount, "does not match calculated total")
    end
  end

  def pickup_delivery_charge_is_zero
    return unless pickup?
    return unless valid_monetary_value?(delivery_charge)

    unless delivery_charge.zero?
      errors.add(:delivery_charge, "must be zero for shop pickup")
    end
  end

  def address_belongs_to_customer
    return unless address && user

    if address.user_id != user.id
      errors.add(:address, "must belong to the order customer")
    end
  end

  def valid_monetary_value?(value)
    value.is_a?(Numeric) && value.finite?
  end
end
