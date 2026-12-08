require "test_helper"

class ReviewTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  STATUSES = %w[pending approved rejected].freeze
  PRODUCT_STATUSES = %w[pending confirmed processing out_for_delivery ready_for_pickup cancelled].freeze
  BOOKING_STATUSES = %w[pending confirmed rescheduled in_progress rejected cancelled].freeze

  setup do
    @customer = create_customer
    @other_customer = create_customer
    @admin = create_admin
    suffix = SecureRandom.hex(8)
    @category = Category.create!(name: "Review Category #{suffix}")
    @brand = Brand.create!(name: "Review Brand #{suffix}")
    @product = Product.create!(
      category: @category, brand: @brand, name: "Review Battery #{suffix}", sku: "REVIEW-#{suffix}",
      capacity_ah: 150, mrp: 150, selling_price: 100, exchange_discount: 10,
      exchange_available: true, warranty_months: 24
    )
    @service_type = ServiceType.create!(
      name: "Review Service #{suffix}", base_price: 25, duration_minutes: 30
    )
    @service_area = ServiceArea.create!(
      area_name: "Review Area #{suffix}", city: "Bengaluru", pincode: unique_pincode
    )
    @requested_slot = ServiceSlot.create!(
      starts_at: reference_time, ends_at: reference_time + 1.hour, max_bookings: 2
    )
    @item = create_order_item(user: @customer, order_status: "delivered")
    @booking = create_booking(user: @customer, booking_status: :completed)
  end

  test "forward associations have the approved targets keys and optional settings" do
    {
      user: [ User, "user_id", false ],
      order_item: [ OrderItem, "order_item_id", true ],
      service_booking: [ ServiceBooking, "service_booking_id", true ],
      moderated_by: [ User, "moderated_by_id", true ]
    }.each do |name, (model, key, optional)|
      association = Review.reflect_on_association(name)

      assert_equal :belongs_to, association&.macro
      assert_equal model, association.klass
      assert_equal key, association.foreign_key
      assert_equal optional, association.options.fetch(:optional, false)
    end
  end

  test "valid product and service reviews persist with only their selected target" do
    product = create_review.reload
    service = create_review(order_item: nil, service_booking: @booking).reload

    assert_equal @customer, product.user
    assert_equal @item, product.order_item
    assert_nil product.service_booking
    assert_equal @customer, service.user
    assert_equal @booking, service.service_booking
    assert_nil service.order_item
  end

  test "reviewing user is required and invalid user references do not raise" do
    [ { user: nil }, { user: nil, user_id: User.maximum(:id) + 1 } ].each do |attributes|
      review = build_review(**attributes)

      assert_nothing_raised { assert_not review.valid? }
      assert review.errors.of_kind?(:user, :blank), review.errors.to_hash.inspect
      assert_includes review.errors[:user], "must be an existing user"
      assert_not review.save
      assert_not_predicate review, :persisted?
    end
  end

  test "reverse associations have the approved class keys inverses and deletion policies" do
    [
      [ User, :reviews, "user_id", nil ],
      [ User, :moderated_reviews, "moderated_by_id", :moderated_by ],
      [ OrderItem, :reviews, "order_item_id", nil ],
      [ ServiceBooking, :reviews, "service_booking_id", nil ]
    ].each do |model, name, key, inverse|
      association = model.reflect_on_association(name)

      assert_equal :has_many, association&.macro
      assert_equal Review, association.klass
      assert_equal key, association.foreign_key
      assert_equal :restrict_with_error, association.options[:dependent]
      assert_equal inverse, association.inverse_of&.name if inverse
    end
  end

  test "persisted reverse associations keep authored and moderated reviews separate" do
    authored_item = create_order_item(user: @admin)
    authored = create_review(user: @admin, order_item: authored_item)
    moderated = create_review(
      user: @other_customer, order_item: create_order_item(user: @other_customer),
      status: :approved, moderated_by: @admin, moderated_at: reference_time
    )

    assert_equal [ authored.id ], @admin.reload.reviews.ids
    assert_equal [ moderated.id ], @admin.moderated_reviews.ids
    assert_equal [ authored.id ], authored_item.reload.reviews.ids
    assert_empty @booking.reload.reviews
  end

  test "exactly one foreign key target is required" do
    assert_predicate build_review, :valid?
    assert_predicate build_review(order_item: nil, service_booking: @booking), :valid?

    [ build_review(service_booking: @booking), build_review(order_item: nil) ].each do |review|
      assert_not review.valid?
      assert review.errors.added?(:base, "must belong to exactly one order item or service booking")
    end
  end

  test "unsaved product and service targets are rejected with target errors" do
    unsaved_item = @item.dup
    unsaved_booking = @booking.dup

    [
      [ build_review(order_item: unsaved_item), :order_item ],
      [ build_review(order_item: nil, service_booking: unsaved_booking), :service_booking ]
    ].each do |review, attribute|
      assert_nothing_raised { review.valid? }
      assert review.errors.of_kind?(attribute, "must be an existing #{attribute.to_s.tr("_", " ")}")
      assert_not review.save
    end
  end

  test "nonexistent target ids are rejected without unexpected exceptions" do
    [
      [ { order_item: nil, order_item_id: OrderItem.maximum(:id) + 1 }, :order_item ],
      [ { order_item: nil, service_booking_id: ServiceBooking.maximum(:id) + 1 }, :service_booking ]
    ].each do |attributes, target|
      review = build_review(**attributes)

      assert_nothing_raised { review.valid? }
      assert_predicate review.errors[target], :present?
      assert_not review.save
    end
  end

  test "mixed persisted and unsaved targets are invalid" do
    review = build_review(service_booking: @booking.dup)

    assert_not review.valid?
    assert review.errors.of_kind?(:service_booking, "must be an existing service booking")
    assert_not review.save
  end

  test "ratings one through five validate and persist exactly" do
    (1..5).each do |rating|
      item = create_order_item(user: @customer)
      review = create_review(order_item: item, rating: rating).reload

      assert_equal rating, review.rating
      assert_instance_of Integer, review.rating
    end
  end

  test "out of range missing blank and nonnumeric ratings are rejected" do
    [ -2, -1, 0, 6, 99, nil, "", "not-a-number" ].each do |rating|
      review = build_review(rating: rating)

      rating.nil? ? assert_nil(review.rating_before_type_cast) : assert_equal(rating, review.rating_before_type_cast)
      assert_not review.valid?, "Expected rating #{rating.inspect} to be invalid"
      assert_predicate review.errors[:rating], :present?
    end
  end

  test "fractional rating is rejected before integer type casting can hide it" do
    review = build_review(rating: 3.5)

    assert_equal 3.5, review.rating_before_type_cast
    assert_not review.valid?
    assert review.errors.of_kind?(:rating, :not_an_integer), review.errors.to_hash.inspect
  end

  test "comment is optional and blank or normal text is accepted" do
    [ nil, "", "A dependable battery." ].each do |comment|
      review = build_review(comment: comment)

      assert_predicate review, :valid?
      comment.nil? ? assert_nil(review.comment) : assert_equal(comment, review.comment)
    end
  end

  test "multiline comment persists unchanged" do
    comment = "Strong starting power.\nStill reliable after a long trip."

    assert_equal comment, create_review(comment: comment).reload.comment
  end

  test "status uses the exact string mapping and defaults to pending" do
    assert_equal STATUSES.index_with(&:itself), Review.statuses
    assert_equal "pending", Review.new.status
    assert_predicate build_review, :status_pending?
  end

  test "all statuses persist with prefixed predicates and scopes" do
    reviews = STATUSES.index_with do |status|
      moderation = status == "pending" ? {} : { moderated_by: @admin, moderated_at: reference_time }
      create_review(order_item: create_order_item(user: @customer), status: status, **moderation).reload
    end
    scope = Review.where(id: reviews.values.map(&:id))

    reviews.each do |status, expected|
      assert_equal status, expected.status
      assert_equal [ expected.id ], scope.public_send("status_#{status}").ids
      STATUSES.each do |predicate_status|
        assert_equal status == predicate_status, expected.public_send("status_#{predicate_status}?")
      end
    end
  end

  test "unsupported nil and blank statuses are rejected with status errors" do
    [ "hidden", nil, "", "   " ].each do |status|
      review = build_review(status: status)

      assert_not review.valid?
      assert_predicate review.errors[:status], :present?
    end
  end

  test "product ownership accepts own item and rejects another customers item" do
    assert_predicate build_review, :valid?
    foreign_item = create_order_item(user: @other_customer)
    review = build_review(order_item: foreign_item)

    assert_not review.valid?
    assert review.errors.of_kind?(:order_item, "must belong to the reviewing user")
  end

  test "service ownership accepts own booking and rejects another customers booking" do
    assert_predicate build_review(order_item: nil, service_booking: @booking), :valid?
    foreign_booking = create_booking(user: @other_customer, booking_status: :completed)
    review = build_review(order_item: nil, service_booking: foreign_booking)

    assert_not review.valid?
    assert review.errors.of_kind?(:service_booking, "must belong to the reviewing user")
  end

  test "unsaved reviewing user cannot bypass product review ownership" do
    unsaved_customer = User.new(phone: unique_phone)
    review = build_review(user: unsaved_customer)
    order = @item.order

    assert_predicate unsaved_customer, :valid?
    assert_predicate @item, :persisted?
    assert_predicate @item, :valid?
    assert_equal "delivered", order.order_status
    assert_equal @customer.id, order.user_id
    assert_nil review.user_id
    assert_not review.valid?
    assert_includes review.errors[:user], "must be an existing user"

    assert_no_difference [ "User.count", "Review.count" ] do
      assert_not review.save
      assert_raises(ActiveRecord::RecordInvalid) { review.save! }
    end

    assert_not_predicate review, :persisted?
    assert_not_predicate unsaved_customer, :persisted?
    assert_equal @customer.reload.id, order.reload.user_id
    assert_equal order.id, @item.reload.order_id
  end

  test "unsaved reviewing user cannot bypass service review ownership" do
    unsaved_customer = User.new(phone: unique_phone)
    review = build_review(user: unsaved_customer, order_item: nil, service_booking: @booking)

    assert_predicate unsaved_customer, :valid?
    assert_predicate @booking, :persisted?
    assert_predicate @booking, :valid?
    assert_predicate @booking, :booking_status_completed?
    assert_equal @customer.id, @booking.user_id
    assert_nil review.user_id
    assert_not review.valid?
    assert_includes review.errors[:user], "must be an existing user"

    assert_no_difference [ "User.count", "Review.count" ] do
      assert_not review.save
    end

    assert_not_predicate review, :persisted?
    assert_not_predicate unsaved_customer, :persisted?
    assert_equal @customer.id, @booking.reload.user_id
  end

  test "persisted review rejects reassignment to an unsaved user or a nonowner" do
    review = create_review
    unsaved_customer = User.new(phone: unique_phone)

    assert_predicate unsaved_customer, :valid?
    assert_no_difference [ "User.count", "Review.count" ] do
      assert_not review.update(user: unsaved_customer)
      assert_includes review.errors[:user], "must be an existing user"
    end
    assert_not_predicate unsaved_customer, :persisted?
    assert_equal @customer.id, review.reload.user_id

    assert_not review.update(user: @other_customer)
    assert_includes review.errors[:order_item], "must belong to the reviewing user"
    assert_equal @customer.id, review.reload.user_id
  end

  test "reviewer role and activity are not additional model restrictions" do
    inactive_admin = create_admin(status: :inactive)
    review = build_review(user: inactive_admin, order_item: create_order_item(user: inactive_admin))

    assert_predicate review, :valid?
  end

  test "delivered and picked up orders are eligible without fulfillment timestamps" do
    %w[delivered picked_up].each do |status|
      item = create_order_item(user: @customer, order_status: status)
      review = build_review(order_item: item)

      assert_nil item.order.delivered_at
      assert_nil item.order.picked_up_at
      assert_predicate review, :valid?
      review.save!
      assert_equal @customer, review.reload.user
      assert_equal item, review.order_item
    end
  end

  test "all noneligible order statuses are rejected by the review model" do
    (PRODUCT_STATUSES + [ "returned", "refunded" ]).each do |status|
      review = build_review(order_item: create_order_item(user: @customer, order_status: status))

      assert_not review.valid?, "Expected order status #{status.inspect} to be ineligible"
      assert review.errors.of_kind?(:order_item, "order must be delivered or picked up")
    end
  end

  test "completed service booking is eligible without completion time or final settlement" do
    review = build_review(order_item: nil, service_booking: @booking)

    assert_nil @booking.completed_at
    assert_nil @booking.final_price
    assert_equal "pending", @booking.payment_status
    assert_predicate review, :valid?
  end

  test "every noncompleted service booking status is rejected" do
    BOOKING_STATUSES.each do |status|
      review = build_review(
        order_item: nil,
        service_booking: create_booking(user: @customer, booking_status: status)
      )

      assert_not review.valid?, "Expected booking status #{status.inspect} to be ineligible"
      assert review.errors.of_kind?(:service_booking, "must be completed")
    end
  end

  test "same user cannot review the same order item twice" do
    create_review
    duplicate = build_review

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:order_item_id, :taken), duplicate.errors.to_hash.inspect
  end

  test "same user cannot review the same service booking twice" do
    create_review(order_item: nil, service_booking: @booking)
    duplicate = build_review(order_item: nil, service_booking: @booking)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:service_booking_id, :taken), duplicate.errors.to_hash.inspect
  end

  test "same user may review distinct items distinct bookings and both target types" do
    product_reviews = 2.times.map { create_review(order_item: create_order_item(user: @customer)) }
    service_reviews = 2.times.map do
      create_review(order_item: nil, service_booking: create_booking(user: @customer, booking_status: :completed))
    end

    assert_equal 4, Review.where(id: product_reviews + service_reviews).count
    assert_equal 2, @customer.reviews.product_reviews.where(id: product_reviews).count
    assert_equal 2, @customer.reviews.service_reviews.where(id: service_reviews).count
  end

  test "different customers may review their own independent purchases and bookings" do
    other_item = create_order_item(user: @other_customer)
    other_booking = create_booking(user: @other_customer, booking_status: :completed)

    assert_predicate create_review, :persisted?
    assert_predicate create_review(user: @other_customer, order_item: other_item), :persisted?
    assert_predicate create_review(order_item: nil, service_booking: @booking), :persisted?
    assert_predicate create_review(user: @other_customer, order_item: nil, service_booking: other_booking), :persisted?
  end

  test "updating a review does not conflict with its own uniqueness validation" do
    review = create_review

    assert review.update(comment: "Updated after more use", rating: 4)
    assert_equal [ 4, "Updated after more use" ], review.reload.attributes.values_at("rating", "comment")
  end

  test "pending review accepts absent moderation data and timestamps are not generated" do
    review = create_review.reload

    assert_nil review.moderated_by
    assert_nil review.moderated_at
  end

  test "approved and rejected reviews require both moderator and timestamp" do
    %i[approved rejected].each do |status|
      missing_both = build_review(status: status)
      missing_moderator = build_review(status: status, moderated_at: reference_time)
      missing_time = build_review(status: status, moderated_by: @admin)

      assert_not missing_both.valid?
      assert missing_both.errors.of_kind?(:moderated_by, :blank)
      assert missing_both.errors.of_kind?(:moderated_at, :blank)
      assert_not missing_moderator.valid?
      assert missing_moderator.errors.of_kind?(:moderated_by, :blank)
      assert_not missing_time.valid?
      assert missing_time.errors.of_kind?(:moderated_at, :blank)
    end
  end

  test "approved and rejected moderation data persists with an admin" do
    %i[approved rejected].each do |status|
      review = create_review(
        order_item: create_order_item(user: @customer), status: status,
        moderated_by: @admin, moderated_at: reference_time
      ).reload

      assert_equal @admin, review.moderated_by
      assert_equal reference_time, review.moderated_at
      assert_equal status.to_s, review.status
    end
  end

  test "customer nonexistent and unsaved moderators are rejected" do
    nonexistent_id = User.maximum(:id) + 1
    cases = [
      build_review(status: :approved, moderated_by: @customer, moderated_at: reference_time),
      build_review(status: :approved, moderated_by: nil, moderated_by_id: nonexistent_id, moderated_at: reference_time),
      build_review(status: :approved, moderated_by: User.new(role: :admin), moderated_at: reference_time)
    ]

    cases.each do |review|
      assert_nothing_raised { review.valid? }
      assert_not review.valid?
      assert_predicate review.errors[:moderated_by], :present?
    end
  end

  test "pending review may contain moderation information but rejects a customer moderator" do
    pending_admin = build_review(moderated_by: @admin, moderated_at: reference_time)
    pending_customer = build_review(moderated_by: @customer, moderated_at: reference_time)

    assert_predicate pending_admin, :valid?
    assert_not pending_customer.valid?
    assert pending_customer.errors.of_kind?(:moderated_by, "must be an existing admin user")
  end

  test "inactive persisted admin may moderate under the current contract" do
    inactive_admin = create_admin(status: :inactive)
    review = build_review(status: :approved, moderated_by: inactive_admin, moderated_at: reference_time)

    assert_predicate review, :valid?
  end

  test "target helper methods reflect association presence" do
    product = build_review
    service = build_review(order_item: nil, service_booking: @booking)

    assert_predicate product, :product_review?
    assert_not product.service_review?
    assert_not service.product_review?
    assert_predicate service, :service_review?
  end

  test "published and moderation completed helpers are status based" do
    expected = {
      pending: [ false, false ], approved: [ true, true ], rejected: [ false, true ]
    }

    expected.each do |status, (published, completed)|
      review = build_review(status: status)

      assert_equal published, review.published?
      assert_equal completed, review.moderation_completed?
    end
  end

  test "invalid in memory approved review is published and moderation completed by status alone" do
    review = build_review(status: :approved)

    assert_predicate review, :published?
    assert_predicate review, :moderation_completed?
    assert_not review.valid?
    assert review.errors.of_kind?(:moderated_by, :blank)
    assert review.errors.of_kind?(:moderated_at, :blank)
  end

  test "recent scope orders by explicit descending creation time" do
    middle = create_review(order_item: create_order_item(user: @customer), created_at: reference_time + 1.hour)
    newest = create_review(order_item: create_order_item(user: @customer), created_at: reference_time + 2.hours)
    oldest = create_review(order_item: create_order_item(user: @customer), created_at: reference_time)

    assert_equal [ newest.id, middle.id, oldest.id ], Review.where(id: [ middle, newest, oldest ]).recent.ids
  end

  test "product and service scopes select only their persisted target type" do
    product = create_review
    service = create_review(order_item: nil, service_booking: @booking)
    scope = Review.where(id: [ product, service ])

    assert_equal [ product.id ], scope.product_reviews.ids
    assert_equal [ service.id ], scope.service_reviews.ids
  end

  test "published scope includes only approved reviews" do
    reviews = STATUSES.map do |status|
      moderation = status == "pending" ? {} : { moderated_by: @admin, moderated_at: reference_time }
      create_review(order_item: create_order_item(user: @customer), status: status, **moderation)
    end

    assert_equal [ reviews.second.id ], Review.where(id: reviews).published.ids
  end

  test "target published and recent scopes chain in the approved order" do
    product_old = create_review(
      order_item: create_order_item(user: @customer), status: :approved,
      moderated_by: @admin, moderated_at: reference_time, created_at: reference_time
    )
    product_new = create_review(
      order_item: create_order_item(user: @customer), status: :approved,
      moderated_by: @admin, moderated_at: reference_time, created_at: reference_time + 2.hours
    )
    service = create_review(
      order_item: nil, service_booking: @booking, status: :approved,
      moderated_by: @admin, moderated_at: reference_time, created_at: reference_time + 1.hour
    )
    create_review(order_item: create_order_item(user: @customer), created_at: reference_time + 3.hours)
    scope = Review.where(id: [ product_old, product_new, service ])

    assert_equal [ product_new.id, product_old.id ], scope.product_reviews.published.recent.ids
    assert_equal [ service.id ], scope.service_reviews.published.recent.ids
  end

  test "reviewing user destruction is restricted specifically by authored reviews" do
    reviewer = create_customer
    review_id = Review.insert!(database_row(user_id: reviewer.id), returning: %w[id]).rows.dig(0, 0)

    assert_empty reviewer.orders
    assert_empty reviewer.service_bookings
    assert_not reviewer.destroy
    assert reviewer.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "reviews")
    assert User.exists?(reviewer.id)
    assert Review.exists?(review_id)
  end

  test "moderator destruction is restricted specifically by moderated reviews" do
    review = create_review(status: :approved, moderated_by: @admin, moderated_at: reference_time)

    assert_empty @admin.orders
    assert_empty @admin.service_bookings
    assert_not @admin.destroy
    assert @admin.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "moderated reviews")
    assert User.exists?(@admin.id)
    assert Review.exists?(review.id)
  end

  test "order item destruction is restricted and preserves its product review" do
    review = create_review

    assert_empty @item.stock_movements
    assert_empty @item.battery_exchanges
    assert_not @item.destroy
    assert @item.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "reviews")
    assert OrderItem.exists?(@item.id)
    assert_equal @item.id, review.reload.order_item_id
  end

  test "service booking destruction is restricted and preserves its service review" do
    review = create_review(order_item: nil, service_booking: @booking)

    assert_empty @booking.payments
    assert_not @booking.destroy
    assert @booking.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "reviews")
    assert ServiceBooking.exists?(@booking.id)
    assert_equal @booking.id, review.reload.service_booking_id
  end

  test "creating updating and moderating product review preserves parent state" do
    user_snapshot = @customer.slice(:role, :status)
    order_fields = %i[order_status payment_status subtotal exchange_discount delivery_charge total_amount]
    item_fields = %i[quantity total_price]
    order_snapshot = @item.order.slice(*order_fields)
    item_snapshot = @item.slice(*item_fields)
    review = create_review

    review.update!(rating: 4, status: :approved, moderated_by: @admin, moderated_at: reference_time)

    assert_equal user_snapshot, @customer.reload.slice(:role, :status)
    assert_equal order_snapshot, @item.order.reload.slice(*order_fields)
    assert_equal item_snapshot, @item.reload.slice(*item_fields)
  end

  test "creating updating and moderating service review preserves parent state" do
    user_snapshot = @customer.slice(:role, :status)
    booking_fields = %i[booking_status payment_status final_price]
    booking_snapshot = @booking.slice(*booking_fields)
    review = create_review(order_item: nil, service_booking: @booking)

    review.update!(rating: 4, status: :rejected, moderated_by: @admin, moderated_at: reference_time)

    assert_equal user_snapshot, @customer.reload.slice(:role, :status)
    assert_equal booking_snapshot, @booking.reload.slice(*booking_fields)
  end

  test "database enforces named rating check at both boundaries" do
    [ -1, 0, 6 ].each do |rating|
      result = assert_database_violation(ActiveRecord::CheckViolation, PG::CheckViolation, rating: rating)

      assert_equal "reviews_rating_check", constraint_name(result)
    end

    ids = [ 1, 5 ].map do |rating|
      Review.insert!(database_row(order_item_id: create_order_item(user: @customer).id, rating: rating), returning: %w[id])
        .rows.dig(0, 0)
    end
    assert_equal [ 1, 5 ], Review.where(id: ids).order(:rating).pluck(:rating)
  end

  test "database enforces named exactly one target check" do
    result = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation, order_item_id: nil, service_booking_id: nil
    )
    assert_equal "reviews_exactly_one_parent_check", constraint_name(result)

    result = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation, service_booking_id: @booking.id
    )
    assert_equal "reviews_exactly_one_parent_check", constraint_name(result)

    product_id = Review.insert!(database_row, returning: %w[id]).rows.dig(0, 0)
    service_id = Review.insert!(
      database_row(order_item_id: nil, service_booking_id: @booking.id), returning: %w[id]
    ).rows.dig(0, 0)
    assert_equal [ [ @item.id, nil ], [ nil, @booking.id ] ],
      Review.where(id: [ product_id, service_id ]).order(:id).pluck(:order_item_id, :service_booking_id)
  end

  test "database rejects nulls in required review columns" do
    %i[user_id rating status].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database foreign keys point to approved tables and reject nonexistent ids" do
    expected = {
      "user_id" => "users", "order_item_id" => "order_items",
      "service_booking_id" => "service_bookings", "moderated_by_id" => "users"
    }
    keys = Review.with_connection { |connection| connection.foreign_keys(:reviews).index_by(&:column) }

    expected.each do |column, table|
      assert_equal table, keys.fetch(column).to_table
      attributes = valid_attributes_for_foreign_key(column)
      result = assert_database_violation(ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, **attributes)
      assert_equal keys.fetch(column).name, constraint_name(result)
    end
  end

  test "database has all required nonunique and unique indexes" do
    indexes = Review.with_connection { |connection| connection.indexes(:reviews) }

    %w[user_id order_item_id service_booking_id moderated_by_id status].each do |column|
      index = indexes.find { |entry| entry.name == "index_reviews_on_#{column}" }

      assert_equal [ column ], index&.columns
      assert_not index.unique
    end

    [ %w[user_id order_item_id], %w[user_id service_booking_id] ].each do |columns|
      index = indexes.find { |entry| entry.columns == columns }

      assert index.unique
      assert_nil index.where
    end
  end

  test "database unique indexes reject duplicate product and service rows" do
    [
      database_row,
      database_row(order_item_id: nil, service_booking_id: @booking.id)
    ].each do |row|
      Review.insert!(row)
      error = assert_raises(ActiveRecord::RecordNotUnique) do
        Review.transaction(requires_new: true) { Review.insert!(row) }
      end

      assert_instance_of PG::UniqueViolation, error.cause
      assert_match(/index_reviews_on_user_id_and_(order_item_id|service_booking_id)/, constraint_name(error.cause.result))
    end
  end

  test "nullable target columns do not collide in the opposite composite unique index" do
    product_ids = 2.times.map do
      item = create_order_item(user: @customer)
      Review.insert!(database_row(order_item_id: item.id), returning: %w[id]).rows.dig(0, 0)
    end
    service_ids = 2.times.map do
      booking = create_booking(user: @customer, booking_status: :completed)
      Review.insert!(
        database_row(order_item_id: nil, service_booking_id: booking.id), returning: %w[id]
      ).rows.dig(0, 0)
    end

    assert_equal [ nil, nil ], Review.where(id: product_ids).pluck(:service_booking_id)
    assert_equal [ nil, nil ], Review.where(id: service_ids).pluck(:order_item_id)
  end

  test "database columns have approved types nullability primary key and timestamps" do
    Review.with_connection do |connection|
      columns = connection.columns(:reviews).index_by(&:name)
      types = {
        "id" => :integer, "user_id" => :integer, "order_item_id" => :integer,
        "service_booking_id" => :integer, "rating" => :integer, "comment" => :text,
        "status" => :string, "moderated_by_id" => :integer, "moderated_at" => :datetime,
        "created_at" => :datetime, "updated_at" => :datetime
      }
      required = %w[id user_id rating status created_at updated_at]

      assert_equal types, columns.transform_values(&:type)
      assert_equal (types.keys - required).sort, columns.values.select(&:null).map(&:name).sort
      assert_equal "id", connection.primary_key(:reviews)
      %w[id user_id order_item_id service_booking_id moderated_by_id].each do |name|
        assert_equal "bigint", columns.fetch(name).sql_type
      end
    end
  end

  test "database supplies pending status only when status column is omitted" do
    result = Review.insert!(database_row.except(:status), returning: %w[status])

    assert_equal [ [ "pending" ] ], result.rows
  end

  test "direct database writes bypass ownership eligibility moderation and enum validation" do
    ineligible_item = create_order_item(user: @other_customer, order_status: "pending")
    id = Review.insert!(
      database_row(order_item_id: ineligible_item.id, status: "unmoderated-public-state"), returning: %w[id]
    ).rows.dig(0, 0)
    review = Review.find(id)

    assert_equal @customer.id, review.user_id
    assert_equal @other_customer.id, review.order_item.order.user_id
    assert_equal "pending", review.order_item.order.order_status
    assert_equal "unmoderated-public-state", review.status_before_type_cast
    assert_nil review.moderated_by_id
    assert_nil review.moderated_at
  end

  test "later parent ownership or status changes can leave an existing review invalid without revalidation" do
    review = create_review
    @item.order.update!(user: @other_customer, order_status: "pending")

    assert Review.exists?(review.id)
    assert_equal @other_customer.id, review.reload.order_item.order.user_id
    assert_not review.valid?
    assert review.errors.of_kind?(:order_item, "must belong to the reviewing user")
    assert review.errors.of_kind?(:order_item, "order must be delivered or picked up")
  end

  private

  def reference_time
    Time.zone.local(2026, 1, 15, 10)
  end

  def create_customer(status: :active)
    User.create!(phone: unique_phone, status: status)
  end

  def create_admin(status: :active)
    suffix = SecureRandom.hex(8)
    User.create!(
      email: "review-admin-#{suffix}@example.com", role: :admin, status: status,
      password: "review-password-#{suffix}", password_confirmation: "review-password-#{suffix}"
    )
  end

  def unique_phone
    "8#{SecureRandom.random_number(1_000_000_000).to_s.rjust(9, "0")}"
  end

  def unique_pincode
    SecureRandom.random_number(100_000..999_999).to_s
  end

  def create_order_item(user:, order_status: "delivered")
    order = Order.create!(
      user: user, order_number: "REVIEW-ORDER-#{SecureRandom.hex(8)}", fulfillment_type: :pickup,
      payment_method: :cod, payment_status: "pending", order_status: order_status,
      subtotal: 100, exchange_discount: 10, delivery_charge: 0, total_amount: 90
    )
    OrderItem.create!(
      order: order, product: @product, product_name: @product.name, sku: @product.sku,
      quantity: 1, exchange_quantity: 1, warranty_months: 24,
      unit_price: 100, unit_exchange_discount: 10, total_price: 90
    )
  end

  def create_booking(user:, booking_status:)
    ServiceBooking.create!(
      user: user, service_type: @service_type, service_area: @service_area, requested_slot: @requested_slot,
      booking_number: "REVIEW-BOOKING-#{SecureRandom.hex(8)}",
      service_address: { "line" => "12 Battery Road", "city" => "Bengaluru" },
      booking_status: booking_status
    )
  end

  def build_review(user: @customer, order_item: @item, service_booking: nil, rating: 5, **attributes)
    Review.new(
      { user: user, order_item: order_item, service_booking: service_booking, rating: rating }.merge(attributes)
    )
  end

  def create_review(**attributes)
    build_review(**attributes).tap(&:save!)
  end

  def database_row(**attributes)
    {
      user_id: @customer.id, order_item_id: @item.id, service_booking_id: nil,
      rating: 5, status: "pending"
    }.merge(attributes)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    error = assert_raises(rails_class) do
      Review.transaction(requires_new: true) { Review.insert!(database_row(**attributes)) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "reviews", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  def valid_attributes_for_foreign_key(column)
    nonexistent_id = [
      User.maximum(:id), OrderItem.maximum(:id), ServiceBooking.maximum(:id)
    ].compact.max + 1

    case column
    when "user_id"
      { user_id: nonexistent_id }
    when "order_item_id"
      { order_item_id: nonexistent_id }
    when "service_booking_id"
      { order_item_id: nil, service_booking_id: nonexistent_id }
    when "moderated_by_id"
      { moderated_by_id: nonexistent_id }
    end
  end
end
