class Cart < ApplicationRecord
  belongs_to :user, optional: true

  has_many :cart_items, dependent: :destroy
  has_many :products, through: :cart_items

  has_secure_token :session_token

  enum :status, {
    active: "active",
    converted: "converted",
    abandoned: "abandoned"
  }, validate: true

  validates :session_token,
            presence: true,
            uniqueness: true

  def guest?
    user_id.nil?
  end
end
