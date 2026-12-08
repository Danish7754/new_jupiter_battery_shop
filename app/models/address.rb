class Address < ApplicationRecord
  belongs_to :user
  has_many :orders, dependent: :nullify
  enum :address_type, {
    home: "home",
    office: "office",
    other: "other"
  }, validate: true
  has_many :service_bookings, dependent: :nullify

  normalizes :full_name, :phone, :address_line_1,
             :address_line_2, :landmark, :city,
             :state, :pincode,
             with: ->(value) { value.strip.presence }

  validates :full_name, :phone, :address_line_1,
            :city, :state, :pincode, presence: true

  validates :pincode,
            format: { with: /\A[1-9][0-9]{5}\z/ }

  validates :is_default, inclusion: { in: [ true, false ] }

  validate :user_must_be_customer

  scope :default_address, -> {
    where(is_default: true)
  }

  scope :latest_first, -> {
    order(created_at: :desc, id: :desc)
  }

  private

  def user_must_be_customer
    if user.present? && !user.customer?
      errors.add(:user, "must be a customer")
    end
  end
end
