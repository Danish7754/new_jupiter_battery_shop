class ServiceBooking < ApplicationRecord
  belongs_to :user
  belongs_to :service_type
  belongs_to :service_area
  has_many :payments, dependent: :restrict_with_error
  has_many :reviews, dependent: :restrict_with_error
  has_many :notifications, dependent: :restrict_with_error

  belongs_to :requested_slot,
             class_name: "ServiceSlot",
             inverse_of: :requested_service_bookings

  belongs_to :service_slot,
             optional: true

  belongs_to :address,
             optional: true

  belongs_to :confirmed_by,
             class_name: "User",
             inverse_of: :confirmed_service_bookings,
             optional: true

  enum :booking_status, {
    pending: "pending",
    confirmed: "confirmed",
    rescheduled: "rescheduled",
    in_progress: "in_progress",
    completed: "completed",
    rejected: "rejected",
    cancelled: "cancelled"
  }, prefix: true, validate: true

  validates :booking_number,
            presence: true,
            uniqueness: true

  validates :service_address,
            presence: true

  validates :payment_status,
            presence: true

  validates :estimated_price,
            :final_price,
            numericality: {
              greater_than_or_equal_to: 0
            },
            allow_nil: true

  validate :service_address_must_be_an_object
  validate :address_must_belong_to_user
  validate :prices_must_be_finite
  validate :completion_time_must_follow_confirmation

  scope :recent, -> { order(created_at: :desc) }

  def confirmed_slot_assigned?
    service_slot.present?
  end

  def estimated_price_available?
    estimated_price.present?
  end

  def final_price_available?
    final_price.present?
  end

  def price_difference
    return unless estimated_price && final_price

    final_price - estimated_price
  end

  private

  def service_address_must_be_an_object
    return if service_address.nil?
    return if service_address.is_a?(Hash)

    errors.add(:service_address, "must be a JSON object")
  end

  def address_must_belong_to_user
    return unless address && user

    if address.user_id != user.id
      errors.add(:address, "must belong to the booking user")
    end
  end

  def prices_must_be_finite
    [ :estimated_price, :final_price ].each do |attribute|
      value = public_send(attribute)

      next if value.nil?
      next if value.respond_to?(:finite?) && value.finite?

      errors.add(attribute, "must be a finite number")
    end
  end

  def completion_time_must_follow_confirmation
    return unless confirmed_at && completed_at

    if completed_at < confirmed_at
      errors.add(:completed_at, "cannot be before confirmed_at")
    end
  end
end
