require "test_helper"

class StockMovementTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @category = Category.create!(name: "Movement Category")
    @brand = Brand.create!(name: "Movement Brand")
    @product = create_product
    @inventory = Inventory.create!(product: @product, quantity: 10, reserved_quantity: 2, low_stock_threshold: 5)
    customer = User.create!(phone: "9876543210")
    @order = Order.create!(
      user: customer, order_number: "MOV-#{SecureRandom.hex(8)}", fulfillment_type: :pickup,
      payment_method: :cod, subtotal: 100, total_amount: 100
    )
    @order_item = create_order_item(@product)
    @performer = User.create!(phone: "9876543211")
  end

  test "belongs to inventory and optionally to order item and performer" do
    {
      inventory: [ Inventory, "inventory_id", false ],
      order_item: [ OrderItem, "order_item_id", true ],
      performed_by: [ User, "performed_by_id", true ]
    }.each do |name, (model, foreign_key, optional)|
      association = StockMovement.reflect_on_association(name)

      assert_equal :belongs_to, association&.macro
      assert_equal model, association.klass
      assert_equal foreign_key, association.foreign_key
      assert_equal optional, association.options.fetch(:optional, false)
    end
  end

  test "inventory order item and performer have many movements with restricted destruction" do
    {
      Inventory => [ :stock_movements, "inventory_id" ],
      OrderItem => [ :stock_movements, "order_item_id" ],
      User => [ :performed_stock_movements, "performed_by_id" ]
    }.each do |model, (name, foreign_key)|
      association = model.reflect_on_association(name)

      assert_equal :has_many, association&.macro
      assert_equal StockMovement, association.klass
      assert_equal foreign_key, association.foreign_key
      assert_equal :restrict_with_error, association.options[:dependent]
    end
  end

  test "persisted forward and reverse associations select movements by their respective keys" do
    movement = create_movement
    inventory_only = create_movement(order_item: nil, performed_by: nil)

    assert_equal @inventory, movement.reload.inventory
    assert_equal @order_item, movement.order_item
    assert_equal @performer, movement.performed_by
    assert_equal [ movement.id, inventory_only.id ].sort, @inventory.reload.stock_movements.ids.sort
    assert_equal [ movement.id ], @order_item.reload.stock_movements.ids
    assert_equal [ movement.id ], @performer.reload.performed_stock_movements.ids
    assert_nil inventory_only.reload.order_item
    assert_nil inventory_only.performed_by
  end

  test "inventory is required even when an order item is present" do
    movement = build_movement(inventory: nil)

    assert_not movement.valid?
    assert movement.errors.of_kind?(:inventory, :blank)
  end

  test "order item and performer may be absent" do
    assert_predicate build_movement(order_item: nil, performed_by: nil), :valid?
  end

  test "movement types use the exact string backed mapping" do
    types = %w[stock_in stock_out reserve release return adjustment]

    assert_equal types.index_with(&:itself), StockMovement.movement_types
  end

  test "invalid nil and blank movement types are rejected" do
    [ "unknown", nil, "" ].each do |value|
      movement = build_movement(movement_type: value)

      assert_not movement.valid?
      assert movement.errors.of_kind?(:movement_type, :inclusion)
    end
  end

  test "prefixed enum predicates and scopes distinguish all persisted movement types" do
    changes = {
      stock_in: [ 3, 0 ], stock_out: [ -3, 0 ], reserve: [ 0, 2 ],
      release: [ 0, -2 ], return: [ 3, 0 ], adjustment: [ -3, 0 ]
    }
    movements = changes.to_h do |type, (physical, reserved)|
      [ type, create_movement(movement_type: type, quantity_change: physical, reserved_quantity_change: reserved).reload ]
    end
    scope = StockMovement.where(id: movements.values.map(&:id))

    movements.each do |type, expected|
      assert_equal [ expected.id ], scope.public_send("movement_type_#{type}").ids
      movements.each_value do |movement|
        assert_equal expected == movement, movement.public_send("movement_type_#{type}?")
      end
      assert_not_respond_to expected, "#{type}?"
      assert_not_respond_to expected, "#{type}!"
      assert_not_respond_to StockMovement, type
    end
  end

  %i[quantity_change reserved_quantity_change].each do |attribute|
    test "#{attribute} rejects nil and nonnumeric input" do
      { nil => :blank, "not-a-number" => :not_a_number }.each do |value, error|
        movement = build_movement(attribute => value)

        assert_not movement.valid?
        assert movement.errors.of_kind?(attribute, error), "Expected #{error} for #{attribute} with #{value.inspect}"
      end
    end

    test "#{attribute} rejects signed fractions that cast to otherwise valid integers" do
      [ 2, -2 ].each do |integer|
        type = if attribute == :quantity_change
          :adjustment
        else
          integer.positive? ? :reserve : :release
        end
        movement = build_movement(movement_type: type, quantity_change: 0, reserved_quantity_change: 0)
        value = BigDecimal("#{integer}.5")
        movement.public_send("#{attribute}=", value)

        assert_equal integer, movement.public_send(attribute)
        assert_equal value, movement.read_attribute_before_type_cast(attribute)
        assert_not movement.valid?
        assert movement.errors.of_kind?(attribute, :not_an_integer)
        assert_empty movement.errors[:movement_type]
        assert_empty movement.errors[:base]
      end
    end
  end

  test "both zero changes are rejected with a base error" do
    movement = build_movement(quantity_change: 0, reserved_quantity_change: 0)

    assert_not movement.valid?
    assert movement.errors.of_kind?(:base, "at least one quantity must change")
  end

  {
    "stock addition" => [ :stock_in, 5, 0, 5 ],
    "unreserved stock removal" => [ :stock_out, -5, 0, -5 ],
    "reserved stock dispatch" => [ :stock_out, -2, -2, 0 ],
    "reservation" => [ :reserve, 0, 2, -2 ],
    "reservation release" => [ :release, 0, -2, 2 ],
    "return" => [ :return, 4, 0, 4 ],
    "positive adjustment" => [ :adjustment, 3, 0, 3 ],
    "negative adjustment" => [ :adjustment, -3, 0, -3 ]
  }.each do |scenario, (type, physical, reserved, available)|
    test "#{scenario} is valid and reports the correct stock changes" do
      movement = build_movement(movement_type: type, quantity_change: physical, reserved_quantity_change: reserved)

      assert_predicate movement, :valid?, movement.errors.full_messages.join(", ")
      assert_equal available, movement.available_quantity_change
      assert_equal !physical.zero?, movement.physical_stock_changed?
      assert_equal !reserved.zero?, movement.reservation_changed?
    end
  end

  {
    stock_in: [ [ -2, 0 ], [ 2, 1 ] ],
    stock_out: [ [ 2, 0 ], [ -2, -1 ], [ -2, 1 ] ],
    reserve: [ [ 1, 2 ], [ 0, -2 ], [ 0, 0 ] ],
    release: [ [ -1, -2 ], [ 0, 2 ], [ 0, 0 ] ],
    return: [ [ -2, 0 ], [ 0, 0 ], [ 2, 1 ] ],
    adjustment: [ [ 2, 1 ], [ 0, 0 ] ]
  }.each do |type, changes|
    test "#{type} rejects incompatible quantity changes" do
      changes.each do |physical, reserved|
        movement = build_movement(movement_type: type, quantity_change: physical, reserved_quantity_change: reserved)
        context = "#{type} with physical change #{physical} and reserved change #{reserved}"

        assert_not movement.valid?, context
        assert movement.errors.of_kind?(:movement_type, "does not match quantity changes"), context
        assert_empty movement.errors[:base], context unless physical.zero? && reserved.zero?
      end
    end
  end

  test "missing changes are reported as unchanged by the boolean helpers" do
    movement = build_movement(quantity_change: nil, reserved_quantity_change: nil)

    assert_not movement.physical_stock_changed?
    assert_not movement.reservation_changed?
  end

  test "order item for the inventory product is accepted" do
    assert_equal @inventory.product_id, @order_item.product_id
    assert_predicate build_movement, :valid?
  end

  test "order item for a different product is rejected" do
    movement = build_movement(order_item: create_order_item(create_product))

    assert_not movement.valid?
    assert movement.errors.of_kind?(:order_item, "must reference the inventory product")
  end

  test "movement history persists signed changes references notes and timestamps" do
    notes = "Dispatched reserved units"
    movement = create_movement(movement_type: :stock_out, quantity_change: -2, reserved_quantity_change: -2, notes: notes)
    movement.reload

    assert_equal "stock_out", movement.movement_type
    assert_equal(-2, movement.quantity_change)
    assert_equal(-2, movement.reserved_quantity_change)
    assert_equal @inventory.id, movement.inventory_id
    assert_equal @order_item.id, movement.order_item_id
    assert_equal @performer.id, movement.performed_by_id
    assert_equal notes, movement.notes
    assert_predicate movement.created_at, :present?
    assert_predicate movement.updated_at, :present?

    history = movement.attributes
    @inventory.update!(quantity: 15, reserved_quantity: 4)

    assert_equal history, movement.reload.attributes
  end

  test "notes may be nil" do
    assert_nil create_movement(notes: nil).reload.notes
  end

  test "physical movements do not modify inventory quantities" do
    assert_inventory_unchanged { create_movement(movement_type: :stock_out, quantity_change: -3) }
  end

  test "reservation movements do not modify inventory quantities" do
    assert_inventory_unchanged { create_movement(movement_type: :reserve, quantity_change: 0, reserved_quantity_change: 2) }
  end

  test "inventory destruction is restricted by stock movements" do
    movement = create_movement

    assert_restricted_destruction @inventory, "stock movements"
    assert_equal @inventory.id, movement.reload.inventory_id
  end

  test "order item destruction is restricted by stock movements" do
    movement = create_movement

    assert_restricted_destruction @order_item, "stock movements"
    assert_equal @order_item.id, movement.reload.order_item_id
  end

  test "performer destruction is restricted specifically by performed stock movements" do
    movement = create_movement

    assert_empty @performer.addresses
    assert_empty @performer.carts
    assert_empty @performer.orders
    assert_restricted_destruction @performer, "performed stock movements"
    assert_equal @performer.id, movement.reload.performed_by_id
  end

  test "database rejects zero physical and reserved changes by the named check" do
    result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, quantity_change: 0)

    assert_equal "stock_movements_nonzero_change_check", result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database accepts signed changes and allows either individual change to be zero" do
    {
      stock_in: [ 3, 0 ], stock_out: [ -3, 0 ], reserve: [ 0, 2 ], release: [ 0, -2 ]
    }.each do |type, (physical, reserved)|
      row = database_row(movement_type: type, quantity_change: physical, reserved_quantity_change: reserved)

      assert_equal [ physical, reserved ], insert_returning(row, %w[quantity_change reserved_quantity_change])
    end
  end

  test "database rejects nulls in each required column" do
    %i[inventory_id movement_type quantity_change reserved_quantity_change].each do |column|
      row = column == :quantity_change ? { reserved_quantity_change: 2, movement_type: "reserve" } : {}
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, **row.merge(column => nil))

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  { inventory_id: Inventory, order_item_id: OrderItem, performed_by_id: User }.each do |column, parent|
    test "database enforces the #{column} foreign key and indexes it" do
      StockMovement.with_connection do |connection|
        stock_movements = :stock_movements
        foreign_key = connection.foreign_keys(stock_movements).find do |key|
          key.column == column.to_s && key.to_table == parent.table_name
        end
        assert foreign_key, "Expected #{column} to reference #{parent.table_name}"
        assert connection.index_exists?(stock_movements, column), "Expected an index on #{column}"

        result = assert_database_violation(
          ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, column => parent.maximum(:id) + 1
        )

        assert_equal foreign_key.name, result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
      end
    end
  end

  test "database permits null order item performer and notes" do
    row = database_row(order_item_id: nil, performed_by_id: nil, notes: nil)

    assert_equal [ nil, nil, nil ], insert_returning(row, %w[order_item_id performed_by_id notes])
  end

  test "database defaults an omitted physical change to zero" do
    row = database_row(movement_type: "reserve", reserved_quantity_change: 2).except(:quantity_change)

    assert_equal [ 0, 2 ], insert_returning(row, %w[quantity_change reserved_quantity_change])
  end

  test "database defaults an omitted reserved change to zero" do
    row = database_row.except(:reserved_quantity_change)

    assert_equal [ 3, 0 ], insert_returning(row, %w[quantity_change reserved_quantity_change])
  end

  test "database column types match the stock movement schema" do
    columns = StockMovement.with_connection { |connection| connection.columns(:stock_movements).index_by(&:name) }
    {
      "id" => "bigint", "inventory_id" => "bigint", "order_item_id" => "bigint", "performed_by_id" => "bigint",
      "movement_type" => "character varying", "quantity_change" => "integer",
      "reserved_quantity_change" => "integer", "notes" => "text"
    }.each do |column, type|
      assert_equal type, columns.fetch(column).sql_type
    end
    %w[created_at updated_at].each do |column|
      assert_match(/\Atimestamp\b/, columns.fetch(column).sql_type)
    end
  end

  private

  def create_product
    suffix = SecureRandom.hex(8)
    Product.create!(
      category: @category, brand: @brand, name: "Movement Battery #{suffix}", sku: "MOV-#{suffix}",
      capacity_ah: 150, mrp: 150, selling_price: 100
    )
  end

  def create_order_item(product)
    OrderItem.create!(
      order: @order, product: product, product_name: product.name, sku: product.sku,
      quantity: 1, unit_price: product.selling_price, total_price: product.selling_price
    )
  end

  def build_movement(**attributes)
    StockMovement.new({
      inventory: @inventory, order_item: @order_item, performed_by: @performer,
      movement_type: :stock_in, quantity_change: 3, reserved_quantity_change: 0
    }.merge(attributes))
  end

  def create_movement(**attributes)
    build_movement(**attributes).tap(&:save!)
  end

  def assert_inventory_unchanged
    assert_no_changes -> { @inventory.reload.attributes.values_at("quantity", "reserved_quantity") } do
      yield
    end
  end

  def assert_restricted_destruction(parent, association_name)
    assert_not parent.destroy
    assert parent.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: association_name)
    assert parent.class.exists?(parent.id)
  end

  def database_row(**attributes)
    {
      inventory_id: @inventory.id, order_item_id: @order_item.id, performed_by_id: @performer.id,
      movement_type: "stock_in", quantity_change: 3, reserved_quantity_change: 0, notes: "Audit note"
    }.merge(attributes)
  end

  def insert_returning(row, columns)
    StockMovement.insert!(row, returning: columns).rows.fetch(0)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    row = database_row(**attributes)
    error = assert_raises(rails_class) do
      StockMovement.transaction(requires_new: true) { StockMovement.insert!(row) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "stock_movements", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end
end
