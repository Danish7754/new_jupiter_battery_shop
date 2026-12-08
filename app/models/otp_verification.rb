class OtpVerification < ApplicationRecord
  MAX_ATTEMPTS = 3

  normalizes :phone, with: ->(phone) { phone.strip.presence }

  validates :phone, presence: true
  validates :otp_digest, presence: true
  validates :expires_at, presence: true

  validates :attempts,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            }

  scope :for_phone, ->(phone) { where(phone: phone) }

  scope :unexpired, -> {
    where("expires_at > ?", Time.current)
  }

  scope :unconsumed, -> {
    where(consumed_at: nil)
  }

  scope :latest_first, -> {
    order(created_at: :desc, id: :desc)
  }

  def expired?
    expires_at.nil? || expires_at <= Time.current
  end

  def verified?
    verified_at.present?
  end

  def consumed?
    consumed_at.present?
  end

  def attempts_exceeded?
    attempts.nil? || attempts >= MAX_ATTEMPTS
  end

  def usable?
    !expired? && !consumed? && !verified? && !attempts_exceeded?
  end
end
