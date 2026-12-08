class ServiceType < ApplicationRecord
  before_validation :generate_slug
  has_many :service_bookings, dependent: :restrict_with_error

  validates :name, presence: true
  validates :slug,
            presence: true,
            uniqueness: true,
            format: { with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }

  validates :base_price,
            presence: true,
            numericality: { greater_than_or_equal_to: 0 }

  validates :duration_minutes,
            presence: true,
            numericality: { only_integer: true, greater_than: 0 }

  validates :is_active, inclusion: { in: [ true, false ] }

  validate :base_price_is_finite

  scope :active, -> { where(is_active: true) }
  scope :inactive, -> { where(is_active: false) }

  def free?
    base_price.present? && base_price.zero?
  end

  private

  def generate_slug
    if slug.blank? && name.present?
      self.slug = name.parameterize
    end
  end

  def base_price_is_finite
    return if base_price.nil? || base_price.finite?

    errors.add(:base_price, "must be a finite number")
  end
end
