class User < ApplicationRecord
  has_secure_password validations: false, reset_token: false
  has_many :addresses

  has_many :carts, dependent: :restrict_with_error
  has_many :orders, dependent: :restrict_with_error

  has_many :performed_stock_movements, class_name: "StockMovement", foreign_key: :performed_by_id, dependent: :restrict_with_error

  has_many :service_bookings,
         dependent: :restrict_with_error

  has_many :notifications, dependent: :restrict_with_error

  has_many :confirmed_service_bookings,
         class_name: "ServiceBooking",
         foreign_key: :confirmed_by_id,
         inverse_of: :confirmed_by,
         dependent: :restrict_with_error

  has_many :reviews, dependent: :restrict_with_error

  has_many :moderated_reviews,
         class_name: "Review",
         foreign_key: :moderated_by_id,
         inverse_of: :moderated_by,
         dependent: :restrict_with_error

  enum :role, {
    customer: "customer",
    admin: "admin"
  }, validate: true

  enum :status, {
    active: "active",
    inactive: "inactive"
  }, validate: true

  normalizes :email, with: ->(email) { email.strip.downcase.presence }
  normalizes :phone, with: ->(phone) { phone.strip.presence }

  validates :phone, presence: true, if: :customer?
  validates :email, presence: true, if: :admin?

  validates :phone, uniqueness: true, allow_nil: true
  validates :email, uniqueness: true, allow_nil: true

  validates :email,
            format: { with: URI::MailTo::EMAIL_REGEXP },
            allow_nil: true

  validates :password_digest, presence: true, if: :admin?

  validates :password,
            length: { minimum: 12 },
            confirmation: true,
            allow_nil: true

  validate :password_byte_length

  private

  def password_byte_length
    if password.present? && password.bytesize > 72
      errors.add(:password, "must not exceed 72 bytes")
    end
  end
end
