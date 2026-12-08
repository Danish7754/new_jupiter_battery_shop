class StockMovement < ApplicationRecord
  belongs_to :inventory
  belongs_to :order_item, optional: true

  belongs_to :performed_by,
             class_name: "User",
             optional: true

  enum :movement_type, {
    stock_in: "stock_in",
    stock_out: "stock_out",
    reserve: "reserve",
    release: "release",
    return: "return",
    adjustment: "adjustment"
  }, prefix: true, validate: true

  validates :quantity_change,
            :reserved_quantity_change,
            presence: true,
            numericality: { only_integer: true }

  validate :at_least_one_quantity_changed
  validate :movement_type_matches_changes
  validate :order_item_matches_inventory_product

  def available_quantity_change
    quantity_change - reserved_quantity_change
  end

  def physical_stock_changed?
    quantity_change.present? && !quantity_change.zero?
  end

  def reservation_changed?
    reserved_quantity_change.present? &&
      !reserved_quantity_change.zero?
  end

  private

  def at_least_one_quantity_changed
    return unless valid_quantity_changes?

    if quantity_change.zero? && reserved_quantity_change.zero?
      errors.add(:base, "at least one quantity must change")
    end
  end

  def movement_type_matches_changes
    return unless valid_quantity_changes?

    valid_changes = case movement_type
    when "stock_in", "return"
      quantity_change.positive? &&
        reserved_quantity_change.zero?
    when "stock_out"
      quantity_change.negative? &&
        (reserved_quantity_change.zero? ||
          reserved_quantity_change == quantity_change)
    when "reserve"
      quantity_change.zero? &&
        reserved_quantity_change.positive?
    when "release"
      quantity_change.zero? &&
        reserved_quantity_change.negative?
    when "adjustment"
      !quantity_change.zero? &&
        reserved_quantity_change.zero?
    else
      return
    end

    unless valid_changes
      errors.add(:movement_type, "does not match quantity changes")
    end
  end

  def order_item_matches_inventory_product
    return unless order_item && inventory

    if order_item.product_id != inventory.product_id
      errors.add(:order_item, "must reference the inventory product")
    end
  end

  def valid_quantity_changes?
    quantity_change.is_a?(Integer) &&
      reserved_quantity_change.is_a?(Integer)
  end
end
