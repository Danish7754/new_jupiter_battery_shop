class BatteryExchange < ApplicationRecord
  belongs_to :order_item

  enum :status, {
    pending: "pending",
    collected: "collected",
    rejected: "rejected",
    cancelled: "cancelled"
  }, prefix: true, validate: true

  validates :old_battery_capacity_ah,
            numericality: {
              greater_than: 0
            },
            allow_nil: true

  validates :exchange_value,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0
            }

  validates :collected_at,
            presence: true,
            if: :status_collected?

  validate :monetary_values_must_be_finite
  validate :order_item_must_allow_exchange
  validate :exchange_value_must_match_order_item

  scope :recent, -> { order(created_at: :desc) }

  def collection_pending?
    status_pending?
  end

  def collection_completed?
    status_collected? && collected_at.present?
  end

  def collection_timestamp_recorded?
    collected_at.present?
  end

  private

  def monetary_values_must_be_finite
    [ :old_battery_capacity_ah, :exchange_value ].each do |attribute|
      value = public_send(attribute)

      next if value.nil?
      next if value.respond_to?(:finite?) && value.finite?

      errors.add(attribute, "must be a finite number")
    end
  end

  def order_item_must_allow_exchange
    return unless order_item
    return if order_item.exchange_quantity.to_i.positive?

    errors.add(:order_item, "must have a positive exchange quantity")
  end

  def exchange_value_must_match_order_item
    return unless order_item && exchange_value
    return unless exchange_value.finite?

    expected_value = order_item.unit_exchange_discount

    return if expected_value.nil?
    return if exchange_value == expected_value

    errors.add(
      :exchange_value,
      "must match the order item unit exchange discount"
    )
  end
end
