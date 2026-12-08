class Review < ApplicationRecord
  belongs_to :user
  belongs_to :order_item, optional: true
  belongs_to :service_booking, optional: true

  belongs_to :moderated_by,
             class_name: "User",
             optional: true

  enum :status, {
    pending: "pending",
    approved: "approved",
    rejected: "rejected"
  }, prefix: true, validate: true

  validates :rating,
            presence: true,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 1,
              less_than_or_equal_to: 5
            }

  validates :order_item_id,
            uniqueness: { scope: :user_id },
            allow_nil: true

  validates :service_booking_id,
            uniqueness: { scope: :user_id },
            allow_nil: true

  validates :moderated_by,
            :moderated_at,
            presence: true,
            if: :moderation_completed?

  validate :exactly_one_review_target
  validate :review_target_must_be_persisted
  validate :review_target_must_belong_to_user
  validate :order_must_be_fulfilled
  validate :service_booking_must_be_completed
  validate :moderator_must_be_admin
  validate :reviewing_user_must_be_persisted

  scope :recent, -> { order(created_at: :desc) }
  scope :product_reviews, -> { where.not(order_item_id: nil) }
  scope :service_reviews, -> { where.not(service_booking_id: nil) }
  scope :published, -> { where(status: "approved") }

  def product_review?
    order_item.present?
  end

  def service_review?
    service_booking.present?
  end

  def published?
    status_approved?
  end

  def moderation_completed?
    status_approved? || status_rejected?
  end

  private

  def exactly_one_review_target
    return if [ order_item_id, service_booking_id ].compact.size == 1

    errors.add(
      :base,
      "must belong to exactly one order item or service booking"
    )
  end

  def review_target_must_be_persisted
    if (order_item_id.present? || order_item.present?) &&
        !order_item&.persisted?
      errors.add(:order_item, "must be an existing order item")
    end

    if (service_booking_id.present? || service_booking.present?) &&
        !service_booking&.persisted?
      errors.add(:service_booking, "must be an existing service booking")
    end
  end

  def review_target_must_belong_to_user
  return unless user_id.present?

  if order_item&.persisted? &&
      !OrderItem.joins(:order).exists?(
        id: order_item_id,
        orders: { user_id: user_id }
      )
    errors.add(:order_item, "must belong to the reviewing user")
  end

  if service_booking&.persisted? &&
      !ServiceBooking.exists?(id: service_booking_id, user_id: user_id)
    errors.add(:service_booking, "must belong to the reviewing user")
  end
  end

  def order_must_be_fulfilled
    return unless order_item
    return if %w[delivered picked_up].include?(order_item.order&.order_status)

    errors.add(:order_item, "order must be delivered or picked up")
  end

  def service_booking_must_be_completed
    return unless service_booking
    return if service_booking.booking_status == "completed"

    errors.add(:service_booking, "must be completed")
  end

  def moderator_must_be_admin
    return if moderated_by_id.nil? && moderated_by.nil?
    return if moderated_by&.persisted? && moderated_by.role == "admin"

    errors.add(:moderated_by, "must be an existing admin user")
  end

  def reviewing_user_must_be_persisted
  return if user&.persisted?

  errors.add(:user, "must be an existing user")
  end

end
