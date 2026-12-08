class Payment < ApplicationRecord
  belongs_to :order, optional: true
  belongs_to :service_booking, optional: true

  enum :payment_method, {
    cod: "cod",
    online: "online"
  }, prefix: true, validate: true

  enum :status, {
    pending: "pending",
    paid: "paid",
    failed: "failed",
    partially_refunded: "partially_refunded",
    refunded: "refunded"
  }, prefix: true, validate: true

  validates :amount,
            :refunded_amount,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0
            }

  validate :exactly_one_parent
  validate :monetary_values_must_be_finite
  validate :refunded_amount_must_not_exceed_amount

  scope :recent, -> { order(created_at: :desc) }
  scope :for_orders, -> { where.not(order_id: nil) }
  scope :for_service_bookings, -> {
    where.not(service_booking_id: nil)
  }

  def order_payment?
    order.present?
  end

  def service_booking_payment?
    service_booking.present?
  end

  def net_amount
    return unless valid_monetary_values?

    amount - refunded_amount
  end

  def partially_refunded?
    return false unless valid_monetary_values?

    refunded_amount.positive? && refunded_amount < amount
  end

  def fully_refunded?
    return false unless valid_monetary_values?

    amount.positive? && refunded_amount == amount
  end

  private

  def exactly_one_parent
    return if order.present? ^ service_booking.present?

    errors.add(
      :base,
      "must belong to exactly one order or service booking"
    )
  end

  def monetary_values_must_be_finite
    [ :amount, :refunded_amount ].each do |attribute|
      value = public_send(attribute)

      next if value.nil?
      next if value.respond_to?(:finite?) && value.finite?

      errors.add(attribute, "must be a finite number")
    end
  end

  def refunded_amount_must_not_exceed_amount
    return unless valid_monetary_values?

    if refunded_amount > amount
      errors.add(:refunded_amount, "cannot exceed amount")
    end
  end

  def valid_monetary_values?
    [ amount, refunded_amount ].all? do |value|
      value.respond_to?(:finite?) &&
        value.finite? &&
        value >= 0
    end
  end
end
