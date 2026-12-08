class ServiceArea < ApplicationRecord
  has_many :orders, dependent: :restrict_with_error
  has_many :service_bookings, dependent: :restrict_with_error

  validates :area_name, :city, :pincode, presence: true

  validates :pincode,
            format: { with: /\A[1-9][0-9]{5}\z/ }

  validates :area_name,
            uniqueness: { scope: [ :city, :pincode ] }

  validates :delivery_charge,
            presence: true,
            numericality: { greater_than_or_equal_to: 0 }

  validates :delivery_available,
            :service_available,
            :is_active,
            inclusion: { in: [ true, false ] }

  scope :active, -> { where(is_active: true) }
  scope :inactive, -> { where(is_active: false) }

  scope :deliverable, -> {
    active.where(delivery_available: true)
  }

  scope :serviceable, -> {
    active.where(service_available: true)
  }

  def deliverable?
    is_active? && delivery_available?
  end

  def serviceable?
    is_active? && service_available?
  end
end
