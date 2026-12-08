require "test_helper"

class NotificationTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  CHANNELS = %w[sms whatsapp in_app].freeze
  STATUSES = %w[pending sent delivered failed].freeze

  setup do
    @user = create_user
    @other_user = create_user
    suffix = SecureRandom.hex(8)
    @service_type = ServiceType.create!(
      name: "Notification Service #{suffix}", base_price: 25, duration_minutes: 30
    )
    @service_area = ServiceArea.create!(
      area_name: "Notification Area #{suffix}", city: "Bengaluru", pincode: unique_pincode
    )
    @requested_slot = ServiceSlot.create!(
      starts_at: reference_time, ends_at: reference_time + 1.hour, max_bookings: 4
    )
    @order = create_order(user: @user)
    @booking = create_booking(user: @user)
  end

  test "forward associations have the approved targets keys and optional settings" do
    {
      user: [ User, "user_id", false ],
      order: [ Order, "order_id", true ],
      service_booking: [ ServiceBooking, "service_booking_id", true ]
    }.each do |name, (model, key, optional)|
      association = Notification.reflect_on_association(name)

      assert_equal :belongs_to, association&.macro
      assert_equal model, association.klass
      assert_equal key, association.foreign_key
      assert_equal optional, association.options.fetch(:optional, false)
    end
  end

  test "general order and service booking notifications persist with only their selected parent" do
    general = create_notification.reload
    order = create_notification(order: @order).reload
    booking = create_notification(service_booking: @booking).reload

    assert_equal @user, general.user
    assert_nil general.order
    assert_nil general.service_booking
    assert_equal @order, order.order
    assert_nil order.service_booking
    assert_equal @booking, booking.service_booking
    assert_nil booking.order
  end

  test "reverse associations have the approved keys and deletion policies" do
    [
      [ User, :notifications, "user_id" ],
      [ Order, :notifications, "order_id" ],
      [ ServiceBooking, :notifications, "service_booking_id" ]
    ].each do |model, name, key|
      association = model.reflect_on_association(name)

      assert_equal :has_many, association&.macro
      assert_equal Notification, association.klass
      assert_equal key, association.foreign_key
      assert_equal :restrict_with_error, association.options[:dependent]
    end
  end

  test "reverse associations return multiple intended records and exclude unrelated records" do
    user_general = create_notification
    first_order = create_notification(order: @order, channel: :sms)
    second_order = create_notification(order: @order, channel: :whatsapp)
    first_booking = create_notification(service_booking: @booking, channel: :sms)
    second_booking = create_notification(service_booking: @booking, channel: :in_app)
    other = create_notification(user: @other_user)

    assert_equal [ user_general, first_order, second_order, first_booking, second_booking ].map(&:id).sort,
      @user.reload.notifications.ids.sort
    assert_equal [ first_order.id, second_order.id ].sort, @order.reload.notifications.ids.sort
    assert_equal [ first_booking.id, second_booking.id ].sort, @booking.reload.notifications.ids.sort
    assert_not_includes @user.notifications.ids, other.id
    assert_empty @order.notifications.where(service_booking_id: @booking.id)
    assert_empty @booking.notifications.where(order_id: @order.id)
  end

  test "channel uses the exact string backed mapping and has no default" do
    assert_equal CHANNELS.index_with(&:itself), Notification.channels
    assert_nil Notification.new.channel
  end

  test "all channels validate persist reload and expose prefixed predicates" do
    CHANNELS.each do |channel|
      notification = create_notification(channel: channel).reload

      assert_equal channel, notification.channel
      CHANNELS.each do |candidate|
        assert_equal channel == candidate, notification.public_send("channel_#{candidate}?")
      end
    end
  end

  test "unsupported nil blank and whitespace channels are rejected with channel errors" do
    [ "email", nil, "", "   " ].each do |value|
      assert_invalid_attribute :channel, value
    end
  end

  test "prefixed channel scopes return only persisted matching records" do
    notifications = CHANNELS.index_with { |channel| create_notification(channel: channel) }
    scope = Notification.where(id: notifications.values)

    CHANNELS.each do |channel|
      assert_equal [ notifications.fetch(channel).id ], scope.public_send("channel_#{channel}").ids
    end
  end

  test "status uses the exact string backed mapping and defaults to pending" do
    assert_equal STATUSES.index_with(&:itself), Notification.statuses
    assert_equal "pending", Notification.new.status
  end

  test "all statuses validate persist reload and expose prefixed predicates" do
    STATUSES.each do |status|
      notification = create_notification(status: status, **supporting_status_attributes(status)).reload

      assert_equal status, notification.status
      STATUSES.each do |candidate|
        assert_equal status == candidate, notification.public_send("status_#{candidate}?")
      end
    end
  end

  test "unsupported nil blank and whitespace statuses are rejected with status errors" do
    [ "queued", nil, "", "   " ].each do |value|
      assert_invalid_attribute :status, value
    end
  end

  test "prefixed status scopes return only persisted matching records" do
    notifications = STATUSES.index_with do |status|
      create_notification(status: status, **supporting_status_attributes(status))
    end
    scope = Notification.where(id: notifications.values)

    STATUSES.each do |status|
      assert_equal [ notifications.fetch(status).id ], scope.public_send("status_#{status}").ids
    end
  end

  test "title presence accepts content and rejects nil empty and whitespace values" do
    assert_predicate build_notification(title: "Battery update"), :valid?
    [ nil, "", "   " ].each { |value| assert_invalid_attribute :title, value, :blank }
  end

  test "message presence accepts content and rejects nil empty and whitespace values" do
    assert_predicate build_notification(message: "Your battery is ready."), :valid?
    [ nil, "", "   " ].each { |value| assert_invalid_attribute :message, value, :blank }
  end

  test "multiline message persists and reloads unchanged" do
    message = "Your battery is ready.\nCollect it from the service counter."

    assert_equal message, create_notification(message: message).reload.message
  end

  test "persisted recipient is accepted while missing and nonexistent recipients are safely rejected" do
    assert_predicate build_notification, :valid?

    [ { user: nil }, { user: nil, user_id: User.maximum(:id) + 1 } ].each do |attributes|
      notification = build_notification(**attributes)

      assert_nothing_raised { notification.valid? }
      assert_not notification.valid?
      assert_predicate notification.errors[:user], :present?
      assert_includes notification.errors[:user], "must be an existing user"
      assert_not notification.save
    end
  end

  test "valid unsaved recipient is rejected without autosaving a general notification" do
    assert_unsaved_recipient_rejected(build_notification(user: User.new(phone: unique_phone)))
  end

  test "valid unsaved recipient is rejected for another users order without changing ownership" do
    unsaved_user = User.new(phone: unique_phone)
    original_owner_id = @order.user_id

    assert_unsaved_recipient_rejected(build_notification(user: unsaved_user, order: @order))
    assert_equal original_owner_id, @order.reload.user_id
  end

  test "valid unsaved recipient is rejected for another users booking without changing ownership" do
    unsaved_user = User.new(phone: unique_phone)
    original_owner_id = @booking.user_id

    assert_unsaved_recipient_rejected(build_notification(user: unsaved_user, service_booking: @booking))
    assert_equal original_owner_id, @booking.reload.user_id
  end

  test "rejected reassignment to an unsaved recipient preserves the persisted recipient" do
    notification = create_notification
    unsaved_user = User.new(phone: unique_phone)

    assert_no_difference [ "User.count", "Notification.count" ] do
      assert_not notification.update(user: unsaved_user)
      assert_includes notification.errors[:user], "must be an existing user"
    end
    assert_not_predicate unsaved_user, :persisted?
    assert_equal @user.id, notification.reload.user_id
  end

  test "zero or one parent is accepted and two parents are rejected with the base error" do
    assert_predicate build_notification, :valid?
    assert_predicate build_notification(order: @order), :valid?
    assert_predicate build_notification(service_booking: @booking), :valid?

    notification = build_notification(order: @order, service_booking: @booking)
    assert_not notification.valid?
    assert notification.errors.added?(:base, "cannot belong to both an order and a service booking")
  end

  test "persisted parents are accepted" do
    assert_predicate build_notification(order: @order), :valid?
    assert_predicate build_notification(service_booking: @booking), :valid?
  end

  test "unsaved parents are rejected with parent errors and are not autosaved" do
    unsaved_order = build_order(user: @user)
    unsaved_booking = build_booking(user: @user)

    [ [ :order, unsaved_order ], [ :service_booking, unsaved_booking ] ].each do |name, parent|
      notification = build_notification(name => parent)

      assert_nothing_raised { notification.valid? }
      assert notification.errors.of_kind?(name, "must be an existing #{name.to_s.tr("_", " ")}")
      assert_no_difference [ "Notification.count", "#{parent.class}.count" ] do
        assert_not notification.save
        assert_raises(ActiveRecord::RecordInvalid) { notification.save! }
      end
      assert_not_predicate parent, :persisted?
      assert_not_predicate notification, :persisted?
    end
  end

  test "nonexistent parent ids are rejected safely with parent errors" do
    [
      [ :order, { order_id: Order.maximum(:id) + 1 } ],
      [ :service_booking, { service_booking_id: ServiceBooking.maximum(:id) + 1 } ]
    ].each do |name, attributes|
      notification = build_notification(**attributes)

      assert_nothing_raised { notification.valid? }
      assert_not notification.valid?
      assert_predicate notification.errors[name], :present?
      assert_not notification.save
    end
  end

  test "mixed persisted and unsaved parent associations are rejected without autosave" do
    unsaved_booking = build_booking(user: @user)
    notification = build_notification(order: @order, service_booking: unsaved_booking)

    assert_not notification.valid?
    assert notification.errors.of_kind?(:service_booking, "must be an existing service booking")
    assert_no_difference [ "Notification.count", "ServiceBooking.count" ] do
      assert_not notification.save
    end
    assert_not_predicate unsaved_booking, :persisted?
  end

  test "recipient accepts own order and rejects another users order" do
    assert_predicate build_notification(order: @order), :valid?
    foreign_order = create_order(user: @other_user)
    notification = build_notification(order: foreign_order)

    assert_not notification.valid?
    assert notification.errors.of_kind?(:order, "must belong to the notification recipient")
  end

  test "recipient accepts own booking and rejects another users booking" do
    assert_predicate build_notification(service_booking: @booking), :valid?
    foreign_booking = create_booking(user: @other_user)
    notification = build_notification(service_booking: foreign_booking)

    assert_not notification.valid?
    assert notification.errors.of_kind?(:service_booking, "must belong to the notification recipient")
  end

  test "general notifications do not require parent ownership" do
    assert_predicate build_notification(user: @other_user), :valid?
  end

  test "missing invalid parent references do not raise ownership validation exceptions" do
    missing_id = [ Order.maximum(:id), ServiceBooking.maximum(:id) ].compact.max.to_i + 1

    [ { order_id: missing_id }, { service_booking_id: missing_id } ].each do |attributes|
      notification = build_notification(**attributes)

      assert_nothing_raised { notification.valid? }
      assert_not notification.valid?
    end
  end

  test "order notification recipient reassignment to a persisted nonowner is rejected" do
    notification = create_notification(order: @order)

    assert_not notification.update(user: @other_user)
    assert notification.errors.of_kind?(:order, "must belong to the notification recipient")
    assert_equal @user.id, notification.reload.user_id
  end

  test "booking notification recipient reassignment to a persisted nonowner is rejected" do
    notification = create_notification(service_booking: @booking)

    assert_not notification.update(user: @other_user)
    assert notification.errors.of_kind?(:service_booking, "must belong to the notification recipient")
    assert_equal @user.id, notification.reload.user_id
  end

  test "dirty order ownership cannot authorize a notification for a nonowner" do
    assert_dirty_parent_rejected(:order, @order)
  end

  test "dirty service booking ownership cannot authorize a notification for a nonowner" do
    assert_dirty_parent_rejected(:service_booking, @booking)
  end

  test "stale cached order ownership cannot authorize a notification for the former owner" do
    assert_stale_parent_rejected(:order, @order)
  end

  test "stale cached service booking ownership cannot authorize a notification for the former owner" do
    assert_stale_parent_rejected(:service_booking, @booking)
  end

  test "persisted order owner can receive a notification with dirty associated ownership" do
    assert_persisted_owner_accepted(:order, @order)
  end

  test "persisted service booking owner can receive a notification with dirty associated ownership" do
    assert_persisted_owner_accepted(:service_booking, @booking)
  end

  test "dirty order ownership cannot authorize notification recipient reassignment" do
    assert_dirty_parent_reassignment_rejected(:order, @order)
  end

  test "dirty service booking ownership cannot authorize notification recipient reassignment" do
    assert_dirty_parent_reassignment_rejected(:service_booking, @booking)
  end

  test "sent timestamp is required only for sent and delivered statuses" do
    assert_predicate build_notification(status: :pending, sent_at: nil), :valid?
    assert_predicate build_notification(status: :failed, failure_reason: "Provider rejected", sent_at: nil), :valid?

    %i[sent delivered].each do |status|
      notification = build_notification(status: status, sent_at: nil)

      assert_not notification.valid?
      assert notification.errors.of_kind?(:sent_at, :blank)
    end
  end

  test "valid sent and delivered timestamps persist and status changes do not generate them" do
    %i[sent delivered].each do |status|
      timestamp = reference_time + 2.hours
      notification = create_notification(status: status, sent_at: timestamp).reload

      assert_equal timestamp, notification.sent_at
    end

    notification = create_notification
    assert_not notification.update(status: :sent)
    assert_nil notification.sent_at
  end

  test "failed status requires a nonblank failure reason" do
    [ nil, "", "   " ].each do |reason|
      notification = build_notification(status: :failed, failure_reason: reason)

      assert_not notification.valid?
      assert notification.errors.of_kind?(:failure_reason, :blank)
    end
  end

  test "valid failure reason persists while other statuses do not require one" do
    failed = create_notification(status: :failed, failure_reason: "Provider timeout").reload
    assert_equal "Provider timeout", failed.failure_reason

    %i[pending sent delivered].each do |status|
      notification = build_notification(status: status, **supporting_status_attributes(status), failure_reason: nil)
      assert_predicate notification, :valid?
    end
  end

  test "read timestamp accepts nil equal and later values and persists" do
    assert_predicate build_notification(read_at: nil), :valid?
    sent_at = reference_time

    [ sent_at, sent_at + 1.minute ].each do |read_at|
      notification = create_notification(sent_at: sent_at, read_at: read_at).reload
      assert_equal read_at, notification.read_at
    end
  end

  test "read timestamp without sent time or before sent time is safely rejected" do
    [
      { sent_at: nil, read_at: reference_time },
      { sent_at: reference_time, read_at: reference_time - 1.second }
    ].each do |attributes|
      notification = build_notification(**attributes)

      assert_nothing_raised { notification.valid? }
      assert_not notification.valid?
      assert_predicate notification.errors[:read_at], :present?
    end
  end

  test "pending and failed notifications may contain consistent read timestamps" do
    pending = build_notification(sent_at: reference_time, read_at: reference_time)
    failed = build_notification(
      status: :failed, failure_reason: "Provider rejected",
      sent_at: reference_time, read_at: reference_time + 1.minute
    )

    assert_predicate pending, :valid?
    assert_predicate failed, :valid?
  end

  test "provider message id is optional for every channel" do
    CHANNELS.each do |channel|
      notification = create_notification(channel: channel, provider_message_id: nil).reload
      assert_nil notification.provider_message_id
    end
  end

  test "provider identifiers persist and duplicate values are permitted" do
    provider_id = "provider-#{SecureRandom.hex(8)}"
    first = create_notification(provider_message_id: provider_id).reload
    second = create_notification(provider_message_id: provider_id).reload

    assert_equal provider_id, first.provider_message_id
    assert_equal provider_id, second.provider_message_id
  end

  test "read and unread helpers describe read timestamp presence" do
    unread = build_notification(read_at: nil)
    read = build_notification(sent_at: reference_time, read_at: reference_time)

    assert_not_predicate unread, :read?
    assert_predicate unread, :unread?
    assert_predicate read, :read?
    assert_not_predicate read, :unread?
  end

  test "successfully sent helper describes sent and delivered status even when record is invalid" do
    assert_not_predicate build_notification(status: :pending), :successfully_sent?
    assert_predicate build_notification(status: :sent, sent_at: nil), :successfully_sent?
    assert_predicate build_notification(status: :delivered, sent_at: nil), :successfully_sent?
    assert_not_predicate build_notification(status: :failed, failure_reason: "Failure"), :successfully_sent?
  end

  test "parent type helpers describe association presence" do
    general = build_notification
    order = build_notification(order: @order)
    booking = build_notification(service_booking: @booking)

    assert_not_predicate general, :order_notification?
    assert_not_predicate general, :service_booking_notification?
    assert_predicate order, :order_notification?
    assert_not_predicate order, :service_booking_notification?
    assert_not_predicate booking, :order_notification?
    assert_predicate booking, :service_booking_notification?
  end

  test "general helper requires both parent ids and associations to be absent" do
    assert_predicate build_notification, :general_notification?
    assert_not_predicate build_notification(order: @order), :general_notification?
    assert_not_predicate build_notification(service_booking: @booking), :general_notification?
    assert_not_predicate build_notification(order: build_order(user: @user)), :general_notification?
    assert_not_predicate build_notification(order_id: Order.maximum(:id) + 1), :general_notification?
  end

  test "recent scope orders explicit timestamps descending regardless of insertion order" do
    middle = create_notification(created_at: reference_time + 1.hour)
    newest = create_notification(created_at: reference_time + 2.hours)
    oldest = create_notification(created_at: reference_time)

    assert_equal [ newest.id, middle.id, oldest.id ],
      Notification.where(id: [ middle, newest, oldest ]).recent.ids
  end

  test "read and unread scopes split persisted notifications by read timestamp" do
    unread = create_notification
    read = create_notification(sent_at: reference_time, read_at: reference_time)
    scope = Notification.where(id: [ unread, read ])

    assert_equal [ read.id ], scope.read.ids
    assert_equal [ unread.id ], scope.unread.ids
  end

  test "parent scopes select order booking and general notifications independently" do
    general = create_notification
    order = create_notification(order: @order)
    booking = create_notification(service_booking: @booking)
    scope = Notification.where(id: [ general, order, booking ])

    assert_equal [ order.id ], scope.for_orders.ids
    assert_equal [ booking.id ], scope.for_service_bookings.ids
    assert_equal [ general.id ], scope.general.ids
  end

  test "user channel unread and recent scopes chain" do
    old = create_notification(channel: :in_app, created_at: reference_time)
    recent = create_notification(channel: :in_app, created_at: reference_time + 2.hours)
    create_notification(channel: :sms, created_at: reference_time + 3.hours)
    create_notification(
      channel: :in_app, sent_at: reference_time, read_at: reference_time,
      created_at: reference_time + 4.hours
    )

    assert_equal [ recent.id, old.id ], @user.notifications.channel_in_app.unread.recent.ids
  end

  test "whatsapp failed and recent scopes chain" do
    old = create_notification(
      channel: :whatsapp, status: :failed, failure_reason: "Old failure", created_at: reference_time
    )
    recent = create_notification(
      channel: :whatsapp, status: :failed, failure_reason: "New failure",
      created_at: reference_time + 2.hours
    )
    create_notification(channel: :sms, status: :failed, failure_reason: "Other channel")

    assert_equal [ recent.id, old.id ],
      Notification.where(id: [ old, recent ]).channel_whatsapp.status_failed.recent.ids
  end

  test "order pending and recent scopes chain" do
    old = create_notification(order: @order, created_at: reference_time)
    recent = create_notification(order: @order, created_at: reference_time + 2.hours)
    create_notification(order: @order, status: :sent, sent_at: reference_time)

    assert_equal [ recent.id, old.id ],
      Notification.where(id: [ old, recent ]).for_orders.status_pending.recent.ids
  end

  test "multiple notification types coexist without overwriting independent state" do
    order_notifications = CHANNELS.map.with_index do |channel, index|
      create_notification(order: @order, channel: channel, created_at: reference_time + index.minutes)
    end
    booking_notifications = 2.times.map do |index|
      create_notification(service_booking: @booking, created_at: reference_time + index.minutes)
    end
    general = create_notification(status: :failed, failure_reason: "Provider timeout")
    order_notifications.second.update!(status: :sent, sent_at: reference_time + 1.hour)

    assert_equal 3, @order.reload.notifications.count
    assert_equal CHANNELS.sort, @order.notifications.pluck(:channel).sort
    assert_equal 2, @booking.reload.notifications.count
    assert_equal 6, @user.reload.notifications.where(id: order_notifications + booking_notifications + [ general ]).count
    assert_predicate order_notifications.first.reload, :status_pending?
    assert_predicate order_notifications.second.reload, :status_sent?
    assert_predicate general.reload, :status_failed?
  end

  test "user destruction is restricted specifically by a general notification" do
    user = create_user
    notification = create_notification(user: user)

    assert_empty user.orders
    assert_empty user.service_bookings
    assert_not user.destroy
    assert user.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "notifications")
    assert User.exists?(user.id)
    assert Notification.exists?(notification.id)
  end

  test "order destruction is restricted and preserves its notification" do
    order = create_order(user: @user)
    notification = create_notification(order: order)

    assert_empty order.order_items
    assert_empty order.payments
    assert_not order.destroy
    assert order.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "notifications")
    assert Order.exists?(order.id)
    assert_equal order.id, notification.reload.order_id
  end

  test "service booking destruction is restricted and preserves its notification" do
    booking = create_booking(user: @user)
    notification = create_notification(service_booking: booking)

    assert_empty booking.payments
    assert_empty booking.reviews
    assert_not booking.destroy
    assert booking.errors.added?(:base, :"restrict_dependent_destroy.has_many", record: "notifications")
    assert ServiceBooking.exists?(booking.id)
    assert_equal booking.id, notification.reload.service_booking_id
  end

  test "notification lifecycle does not change user or order state" do
    user_snapshot = @user.slice(:role, :status)
    fields = %i[order_status payment_status subtotal exchange_discount delivery_charge total_amount]
    order_snapshot = @order.slice(*fields)
    notification = create_notification(order: @order)

    notification.update!(status: :sent, sent_at: reference_time)
    notification.update!(status: :delivered, read_at: reference_time + 1.minute)

    assert_equal user_snapshot, @user.reload.slice(:role, :status)
    assert_equal order_snapshot, @order.reload.slice(*fields)
  end

  test "notification lifecycle does not change user or service booking state" do
    @booking.update!(estimated_price: 20, final_price: 25)
    user_snapshot = @user.slice(:role, :status)
    fields = %i[booking_status payment_status estimated_price final_price]
    booking_snapshot = @booking.slice(*fields)
    notification = create_notification(service_booking: @booking)

    notification.update!(status: :failed, failure_reason: "Provider timeout")
    notification.update!(sent_at: reference_time, read_at: reference_time)

    assert_equal user_snapshot, @user.reload.slice(:role, :status)
    assert_equal booking_snapshot, @booking.reload.slice(*fields)
  end

  test "database named parent check accepts zero or one parent and rejects both" do
    general = Notification.insert!(database_row, returning: %w[order_id service_booking_id])
    order = Notification.insert!(database_row(order_id: @order.id), returning: %w[order_id service_booking_id])
    booking = Notification.insert!(
      database_row(service_booking_id: @booking.id), returning: %w[order_id service_booking_id]
    )

    assert_equal [ [ nil, nil ] ], general.rows
    assert_equal [ [ @order.id, nil ] ], order.rows
    assert_equal [ [ nil, @booking.id ] ], booking.rows

    result = assert_database_violation(
      ActiveRecord::CheckViolation, PG::CheckViolation,
      order_id: @order.id, service_booking_id: @booking.id
    )
    assert_equal "notifications_at_most_one_parent_check", constraint_name(result)
  end

  test "database rejects nulls in every required notification column" do
    %i[user_id title message channel status].each do |column|
      result = assert_database_violation(ActiveRecord::NotNullViolation, PG::NotNullViolation, column => nil)

      assert_equal column.to_s, result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
    end
  end

  test "database foreign keys point to approved tables and reject nonexistent ids" do
    expected = { "user_id" => "users", "order_id" => "orders", "service_booking_id" => "service_bookings" }
    keys = Notification.with_connection do |connection|
      connection.foreign_keys(:notifications).index_by(&:column)
    end

    expected.each do |column, table|
      assert_equal table, keys.fetch(column).to_table
      attributes = foreign_key_violation_attributes(column)
      result = assert_database_violation(
        ActiveRecord::InvalidForeignKey, PG::ForeignKeyViolation, **attributes
      )
      assert_equal keys.fetch(column).name, constraint_name(result)
    end
  end

  test "database has exact column types nullability primary key and timestamps" do
    Notification.with_connection do |connection|
      columns = connection.columns(:notifications).index_by(&:name)
      expected_types = {
        "id" => :integer, "user_id" => :integer, "order_id" => :integer,
        "service_booking_id" => :integer, "title" => :string, "message" => :text,
        "channel" => :string, "status" => :string, "provider_message_id" => :string,
        "sent_at" => :datetime, "read_at" => :datetime, "failure_reason" => :text,
        "created_at" => :datetime, "updated_at" => :datetime
      }

      assert_equal expected_types, columns.transform_values(&:type)
      assert_equal %w[order_id service_booking_id provider_message_id sent_at read_at failure_reason].sort,
        columns.values.select(&:null).map(&:name).sort
      assert_equal "id", connection.primary_key(:notifications)
      %w[id user_id order_id service_booking_id].each do |name|
        assert_equal "bigint", columns.fetch(name).sql_type
      end
      %w[created_at updated_at].each { |name| assert_not columns.fetch(name).null }
    end
  end

  test "database has all seven required nonunique secondary indexes" do
    indexes = Notification.with_connection { |connection| connection.indexes(:notifications).index_by(&:name) }
    expected = {
      "index_notifications_on_user_id" => [ "user_id" ],
      "index_notifications_on_order_id" => [ "order_id" ],
      "index_notifications_on_service_booking_id" => [ "service_booking_id" ],
      "index_notifications_on_status" => [ "status" ],
      "index_notifications_on_channel" => [ "channel" ],
      "index_notifications_on_provider_message_id" => [ "provider_message_id" ],
      "index_notifications_on_user_id_and_read_at" => [ "user_id", "read_at" ]
    }

    expected.each do |name, columns|
      index = indexes.fetch(name)
      assert_equal columns, index.columns
      assert_not index.unique
      assert_nil index.where
    end
  end

  test "database independently supplies pending default when status is omitted" do
    result = Notification.insert!(database_row.except(:status), returning: %w[status])

    assert_equal [ [ "pending" ] ], result.rows
  end

  test "database optional columns accept null values" do
    result = Notification.insert!(
      database_row(
        order_id: nil, service_booking_id: nil, provider_message_id: nil,
        sent_at: nil, read_at: nil, failure_reason: nil
      ),
      returning: %w[order_id service_booking_id provider_message_id sent_at read_at failure_reason]
    )

    assert_equal [ [ nil, nil, nil, nil, nil, nil ] ], result.rows
  end

  test "direct database writes bypass model only validation" do
    row = database_row(
      user_id: @user.id, title: " ", message: " ", channel: "email", status: "queued",
      sent_at: nil, read_at: reference_time, failure_reason: nil
    )

    id = Notification.insert!(row, returning: %w[id]).rows.dig(0, 0)
    notification = Notification.find(id)

    assert_equal "email", notification.channel_before_type_cast
    assert_equal "queued", notification.status_before_type_cast
    assert_nil notification.channel
    assert_nil notification.status
    assert_not notification.valid?
  end

  test "inactive recipients are accepted without an additional model restriction" do
    inactive = create_user(status: :inactive)

    assert_predicate build_notification(user: inactive), :valid?
  end

  test "later parent ownership changes can leave an existing notification invalid" do
    notification = create_notification(order: @order)
    @order.update!(user: @other_user)

    assert_not notification.reload.valid?
    assert notification.errors.of_kind?(:order, "must belong to the notification recipient")
  end

  private

  def assert_dirty_parent_rejected(association, parent)
    parent.user_id = @other_user.id
    notification = build_notification(user: @other_user, association => parent)

    assert_same parent, notification.public_send(association)
    assert_equal notification.user_id, parent.user_id
    assert_equal @user.id, persisted_owner_id(parent)

    assert_ownership_rejected(notification, association)

    assert_equal @user.id, persisted_owner_id(parent)
    assert_same parent, notification.public_send(association)
    assert_equal @other_user.id, parent.user_id
    assert_predicate parent, :will_save_change_to_user_id?
  end

  def assert_stale_parent_rejected(association, parent)
    notification = build_notification(association => parent)
    cached_parent = notification.public_send(association)
    parent.class.find(parent.id).update!(user: @other_user)

    assert_equal notification.user_id, cached_parent.user_id
    assert_not_predicate cached_parent, :will_save_change_to_user_id?
    assert_equal @other_user.id, persisted_owner_id(parent)

    assert_ownership_rejected(notification, association)
  end

  def assert_persisted_owner_accepted(association, parent)
    parent.user_id = @other_user.id
    notification = build_notification(association => parent)

    assert_equal @other_user.id, parent.user_id
    assert_equal @user.id, persisted_owner_id(parent)
    assert_predicate notification, :valid?
    assert_difference "Notification.count", 1 do
      notification.save!
    end

    assert_equal @user.id, persisted_owner_id(parent)
    assert_equal @other_user.id, parent.user_id
    assert_predicate parent, :will_save_change_to_user_id?
    assert_equal @user.id, notification.reload.user_id
    assert_equal parent.id, notification.public_send(association).id
  end

  def assert_dirty_parent_reassignment_rejected(association, parent)
    notification = create_notification(association => parent)
    associated_parent = notification.public_send(association)
    associated_parent.user_id = @other_user.id

    assert_equal @other_user.id, associated_parent.user_id
    assert_equal @user.id, persisted_owner_id(parent)
    assert_not notification.update(user: @other_user)
    assert notification.errors.of_kind?(association, "must belong to the notification recipient")
    assert_equal @user.id, notification.reload.user_id
    assert_equal @user.id, persisted_owner_id(parent)
  end

  def assert_ownership_rejected(notification, association)
    assert_not notification.valid?
    assert notification.errors.of_kind?(association, "must belong to the notification recipient")
    assert_no_difference "Notification.count" do
      assert_not notification.save
      assert_raises(ActiveRecord::RecordInvalid) { notification.save! }
    end
    assert_not_predicate notification, :persisted?
  end

  def persisted_owner_id(parent)
    parent.class.where(id: parent.id).pick(:user_id)
  end

  def reference_time
    Time.zone.local(2026, 1, 15, 10)
  end

  def unique_phone
    "8#{SecureRandom.random_number(10**9).to_s.rjust(9, "0")}"
  end

  def unique_pincode
    SecureRandom.random_number(900_000).then { |number| (number + 100_000).to_s }
  end

  def create_user(**attributes)
    User.create!({ phone: unique_phone }.merge(attributes))
  end

  def build_order(user:)
    Order.new(
      user: user, service_area: @service_area,
      order_number: "NOTIFY-ORD-#{SecureRandom.hex(8)}", fulfillment_type: :delivery,
      subtotal: BigDecimal("100.00"), exchange_discount: BigDecimal("10.00"),
      delivery_charge: BigDecimal("5.00"), total_amount: BigDecimal("95.00"), payment_method: :cod
    )
  end

  def create_order(user:)
    build_order(user: user).tap(&:save!)
  end

  def build_booking(user:)
    ServiceBooking.new(
      user: user, service_type: @service_type, service_area: @service_area,
      requested_slot: @requested_slot, booking_number: "NOTIFY-BOOK-#{SecureRandom.hex(8)}",
      service_address: { "line" => "12 Battery Road", "city" => "Bengaluru" }
    )
  end

  def create_booking(user:)
    build_booking(user: user).tap(&:save!)
  end

  def build_notification(**attributes)
    Notification.new(
      { user: @user, title: "Battery update", message: "Your battery status changed.", channel: :in_app }
        .merge(attributes)
    )
  end

  def create_notification(**attributes)
    build_notification(**attributes).tap(&:save!)
  end

  def supporting_status_attributes(status)
    case status.to_s
    when "sent", "delivered" then { sent_at: reference_time }
    when "failed" then { failure_reason: "Provider rejected the message" }
    else {}
    end
  end

  def assert_invalid_attribute(attribute, value, error = :inclusion)
    notification = build_notification(attribute => value)

    assert_nothing_raised { notification.valid? }
    assert_not notification.valid?
    assert notification.errors.of_kind?(attribute, error),
      "Expected #{attribute}=#{value.inspect} to have #{error.inspect}; got #{notification.errors.to_hash}"
  end

  def assert_unsaved_recipient_rejected(notification)
    unsaved_user = notification.user

    assert_predicate unsaved_user, :valid?
    assert_not notification.valid?
    assert_includes notification.errors[:user], "must be an existing user"
    assert_no_difference [ "User.count", "Notification.count" ] do
      assert_not notification.save
      assert_raises(ActiveRecord::RecordInvalid) { notification.save! }
    end
    assert_not_predicate unsaved_user, :persisted?
    assert_not_predicate notification, :persisted?
  end

  def database_row(**attributes)
    {
      user_id: @user.id, order_id: nil, service_booking_id: nil,
      title: "Database notification", message: "Database message", channel: "in_app", status: "pending"
    }.merge(attributes)
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    error = assert_raises(rails_class) do
      Notification.transaction(requires_new: true) { Notification.insert!(database_row(**attributes)) }
    end

    assert_instance_of postgres_class, error.cause
    result = error.cause.result
    assert_equal "notifications", result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  def foreign_key_violation_attributes(column)
    missing_id = case column
    when "user_id" then User.maximum(:id) + 1
    when "order_id" then Order.maximum(:id) + 1
    when "service_booking_id" then ServiceBooking.maximum(:id) + 1
    end

    { order_id: nil, service_booking_id: nil, column.to_sym => missing_id }
  end
end
