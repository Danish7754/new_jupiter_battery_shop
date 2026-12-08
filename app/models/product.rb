class Product < ApplicationRecord
  belongs_to :category
  belongs_to :brand

  has_many :product_images
  has_one :inventory, dependent: :restrict_with_error
  has_many :cart_items, dependent: :restrict_with_error
  has_many :order_items, dependent: :restrict_with_error

  normalizes :name, :model_number, :description,
             :battery_type, :warranty_details,
             with: ->(value) { value.strip.presence }

  normalizes :slug,
             with: ->(value) { value.strip.downcase.presence }

  normalizes :sku,
             with: ->(value) { value.strip.upcase.presence }

  before_validation :generate_slug

  validates :name, presence: true

  validates :sku, presence: true, uniqueness: true

  validates :slug, presence: true, uniqueness: true, format: {  with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ }

  validates :capacity_ah,
            numericality: { greater_than: 0 }

  validates :voltage,
            numericality: { greater_than: 0 },
            allow_nil: true

  validates :mrp, :selling_price, :exchange_discount,
            numericality: { greater_than_or_equal_to: 0 }

  validates :warranty_months,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0
            },
            allow_nil: true

  validates :is_active, :exchange_available,
            inclusion: { in: [ true, false ] }

  validate :selling_price_cannot_exceed_mrp
  validate :exchange_discount_cannot_exceed_price
  validate :specifications_must_be_hash

  scope :active, -> { where(is_active: true) }

  scope :inactive, -> { where(is_active: false) }

  scope :exchange_eligible, -> {
    where(exchange_available: true)
  }

  scope :by_category, ->(category_id) {
    where(category_id: category_id)
  }

  scope :by_brand, ->(brand_id) {
    where(brand_id: brand_id)
  }

  scope :by_capacity, ->(capacity) {
    where(capacity_ah: capacity)
  }

  scope :price_between, ->(minimum, maximum) {
    where(selling_price: minimum..maximum)
  }

  scope :price_low_to_high, -> {
    order(selling_price: :asc, id: :asc)
  }

  scope :price_high_to_low, -> {
    order(selling_price: :desc, id: :asc)
  }

  scope :latest_first, -> {
    order(created_at: :desc, id: :desc)
  }

  scope :catalog_visible, -> {
    active
      .joins(:category, :brand)
      .merge(Category.active)
      .merge(Brand.active)
  }

  def discount_amount
    mrp - selling_price
  end

  def discount_percentage
    return 0 unless mrp.positive?

    ((discount_amount / mrp) * 100).round(2)
  end

  def price_after_exchange
    return selling_price unless exchange_available?

    selling_price - exchange_discount
  end

  private

  def generate_slug
    if slug.blank? && name.present?
      self.slug = name.parameterize
    end
  end

  def selling_price_cannot_exceed_mrp
    return if selling_price.nil? || mrp.nil?

    if selling_price > mrp
      errors.add(:selling_price, "cannot exceed MRP")
    end
  end

  def exchange_discount_cannot_exceed_price
    return if exchange_discount.nil? || selling_price.nil?

    if exchange_discount > selling_price
      errors.add(:exchange_discount, "cannot exceed selling price")
    end
  end

  def specifications_must_be_hash
    unless specifications.is_a?(Hash)
      errors.add(:specifications, "must be a JSON object")
    end
  end
end
