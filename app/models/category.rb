class Category < ApplicationRecord

  has_many :products
  
  normalizes :name, :description,
             with: ->(value) { value.strip.presence }

  normalizes :slug,
             with: ->(value) { value.strip.downcase.presence }

  before_validation :generate_slug

  validates :name, presence: true

  validates :slug,
            presence: true,
            uniqueness: true,
            format: {
              with: /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
            }

  validates :is_active, inclusion: { in: [true, false] }

  scope :active, -> { where(is_active: true) }

  scope :inactive, -> { where(is_active: false) }

  scope :alphabetical, -> { order(name: :asc) }

  private

  def generate_slug
    if slug.blank? && name.present?
      self.slug = name.parameterize
    end
  end
end
