class Notification < ApplicationRecord
  belongs_to :user
  belongs_to :order, optional: true
  belongs_to :service_booking, optional: true

  enum :channel, {
    sms: "sms",
    whatsapp: "whatsapp",
    in_app: "in_app"
  }, prefix: true, validate: true

  enum :status, {
    pending: "pending",
    sent: "sent",
    delivered: "delivered",
    failed: "failed"
  }, prefix: true, validate: true

  validates :title, :message, presence: true

  validates :sent_at,
            presence: true,
            if: :successfully_sent?

  validates :failure_reason,
            presence: true,
            if: :status_failed?

  validate :recipient_must_be_persisted
  validate :at_most_one_parent
  validate :parent_records_must_be_persisted
  validate :parent_must_belong_to_recipient
  validate :read_time_must_follow_sent_time

  scope :recent, -> { order(created_at: :desc) }
  scope :unread, -> { where(read_at: nil) }
  scope :read, -> { where.not(read_at: nil) }

  scope :for_orders, -> {
    where.not(order_id: nil)
  }

  scope :for_service_bookings, -> {
    where.not(service_booking_id: nil)
  }

  scope :general, -> {
    where(order_id: nil, service_booking_id: nil)
  }

  def read?
    read_at.present?
  end

  def unread?
    !read?
  end

  def successfully_sent?
    status_sent? || status_delivered?
  end

  def order_notification?
    order.present?
  end

  def service_booking_notification?
    service_booking.present?
  end

  def general_notification?
    order_id.nil? && service_booking_id.nil? &&
      order.nil? && service_booking.nil?
  end

  private

  def recipient_must_be_persisted
    return if user&.persisted?

    errors.add(:user, "must be an existing user")
  end

  def at_most_one_parent
    return if [ order_id, service_booking_id ].compact.size <= 1

    errors.add(
      :base,
      "cannot belong to both an order and a service booking"
    )
  end

  def parent_records_must_be_persisted
    if (order_id.present? || order.present?) &&
        !order&.persisted?
      errors.add(:order, "must be an existing order")
    end

    if (service_booking_id.present? || service_booking.present?) &&
        !service_booking&.persisted?
      errors.add(:service_booking, "must be an existing service booking")
    end
  end


  def parent_must_belong_to_recipient
    return unless user&.persisted?

    if order&.persisted? &&
        !Order.exists?(id: order_id, user_id: user_id)
      errors.add(:order, "must belong to the notification recipient")
    end

    if service_booking&.persisted? &&
        !ServiceBooking.exists?(
          id: service_booking_id,
          user_id: user_id
        )
      errors.add(
        :service_booking,
        "must belong to the notification recipient"
      )
    end
  end


  def read_time_must_follow_sent_time
    return unless read_at

    if sent_at.nil?
      errors.add(:read_at, "requires a sent timestamp")
    elsif read_at < sent_at
      errors.add(:read_at, "cannot be before sent_at")
    end
  end
end
