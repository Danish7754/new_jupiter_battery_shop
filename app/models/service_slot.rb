class ServiceSlot < ApplicationRecord
  has_many :requested_service_bookings,
         class_name: "ServiceBooking",
         foreign_key: :requested_slot_id,
         inverse_of: :requested_slot,
         dependent: :restrict_with_error

  has_many :service_bookings, dependent: :restrict_with_error
  validates :starts_at, :ends_at, presence: true

  validates :starts_at,
            uniqueness: { scope: :ends_at }

  validates :max_bookings,
            presence: true,
            numericality: {
              only_integer: true,
              greater_than: 0
            }

  validates :is_active,
            inclusion: { in: [ true, false ] }

  validate :ends_at_must_be_after_starts_at

  scope :active, -> { where(is_active: true) }
  scope :inactive, -> { where(is_active: false) }
  scope :upcoming, -> { where("starts_at > ?", Time.current) }
  scope :chronological, -> { order(starts_at: :asc) }

  def duration_minutes
    return unless starts_at && ends_at

    (ends_at - starts_at) / 60
  end

  def upcoming?
    starts_at.present? && starts_at > Time.current
  end

  def expired?
    ends_at.present? && ends_at <= Time.current
  end

  def bookable?
    is_active? && upcoming?
  end

  private

  def ends_at_must_be_after_starts_at
    return unless starts_at && ends_at

    if ends_at <= starts_at
      errors.add(:ends_at, "must be after starts_at")
    end
  end
end
