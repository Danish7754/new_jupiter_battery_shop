require "test_helper"

class CartTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  # Guest carts and associations

  test "cart is valid without a user" do
    assert_predicate Cart.new, :valid?
  end

  test "cart without a user is a guest cart" do
    cart = Cart.new

    assert_predicate cart, :guest?
    assert_nil cart.user_id
  end

  test "cart belongs to an optional user" do
    association = Cart.reflect_on_association(:user)

    assert_equal :belongs_to, association.macro
    assert_equal true, association.options[:optional]
  end

  test "user has many carts" do
    association = User.reflect_on_association(:carts)

    assert_equal :has_many, association&.macro
  end

  # Secure session tokens

  test "session token is generated before validation" do
    cart = Cart.new

    assert_predicate cart.session_token, :present?
  end

  test "generated session token meets the secure token minimum length" do
    cart = Cart.new

    assert_operator cart.session_token.length, :>=, ActiveRecord::SecureToken::MINIMUM_TOKEN_LENGTH
  end

  test "independently initialized carts receive distinct session tokens" do
    assert_not_equal Cart.new.session_token, Cart.new.session_token
  end

  test "blank session token is rejected" do
    cart = Cart.new
    cart.session_token = ""

    assert_not cart.valid?
    assert cart.errors.of_kind?(:session_token, :blank)
  end

  test "nil session token is rejected" do
    cart = Cart.new
    cart.session_token = nil

    assert_not cart.valid?
    assert cart.errors.of_kind?(:session_token, :blank)
  end

  test "duplicate session token is rejected" do
    existing_cart = Cart.create!
    duplicate = Cart.new(session_token: existing_cart.session_token)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:session_token, :taken)
  end

  test "persisted session token remains unchanged after reload" do
    cart = Cart.create!
    original_token = cart.session_token

    assert_equal original_token, cart.reload.session_token
  end

  # Status defaults and validations

  test "new cart defaults to active status" do
    assert_predicate Cart.new, :active?
  end

  test "approved statuses are valid" do
    %w[active converted abandoned].each do |status|
      assert_predicate Cart.new(status: status), :valid?, "#{status} should be valid"
    end
  end

  test "invalid status is rejected" do
    cart = Cart.new(status: "pending")

    assert_not cart.valid?
    assert cart.errors.of_kind?(:status, :inclusion)
  end

  test "nil status is rejected" do
    cart = Cart.new(status: nil)

    assert_not cart.valid?
    assert cart.errors.of_kind?(:status, :inclusion)
  end

  test "blank status is rejected" do
    cart = Cart.new(status: "")

    assert_not cart.valid?
    assert cart.errors.of_kind?(:status, :inclusion)
  end

  test "status enum contains exactly the approved string backed values" do
    assert_equal(
      { "active" => "active", "converted" => "converted", "abandoned" => "abandoned" },
      Cart.statuses
    )
  end

  test "database default sets status to active" do
    token = SecureRandom.base58(ActiveRecord::SecureToken::MINIMUM_TOKEN_LENGTH)
    Cart.insert!({ session_token: token })

    assert_equal "active", Cart.find_by!(session_token: token).status
  end

  # Enum predicates and scopes

  test "active predicate identifies only active carts" do
    assert_predicate Cart.new(status: :active), :active?
    assert_not Cart.new(status: :converted).active?
  end

  test "converted predicate identifies only converted carts" do
    assert_predicate Cart.new(status: :converted), :converted?
    assert_not Cart.new(status: :abandoned).converted?
  end

  test "abandoned predicate identifies only abandoned carts" do
    assert_predicate Cart.new(status: :abandoned), :abandoned?
    assert_not Cart.new(status: :active).abandoned?
  end

  test "active scope includes active carts and excludes other carts" do
    matching = Cart.create!(status: :active)
    nonmatching = Cart.create!(status: :converted)

    assert_includes Cart.active, matching
    assert_not_includes Cart.active, nonmatching
  end

  test "converted scope includes converted carts and excludes other carts" do
    matching = Cart.create!(status: :converted)
    nonmatching = Cart.create!(status: :abandoned)

    assert_includes Cart.converted, matching
    assert_not_includes Cart.converted, nonmatching
  end

  test "abandoned scope includes abandoned carts and excludes other carts" do
    matching = Cart.create!(status: :abandoned)
    nonmatching = Cart.create!(status: :active)

    assert_includes Cart.abandoned, matching
    assert_not_includes Cart.abandoned, nonmatching
  end

  # Registered customers

  test "cart can be associated with a registered user" do
    user = create_user
    cart = Cart.create!(user: user)

    assert_equal user, cart.reload.user
  end

  test "cart associated with a user is not a guest cart" do
    cart = Cart.new(user: create_user)

    assert_not cart.guest?
  end

  test "user can have multiple carts" do
    user = create_user
    carts = [ Cart.create!(user: user), Cart.create!(user: user) ]

    assert_respond_to user, :carts
    assert_equal carts, user.carts.order(:id).to_a
  end

  test "user destruction is restricted while carts exist" do
    user = create_user
    Cart.create!(user: user)
    association = User.reflect_on_association(:carts)

    assert_equal :restrict_with_error, association&.options&.fetch(:dependent, nil)
    assert_not user.destroy
    assert_predicate user, :persisted?
    assert user.errors.of_kind?(:base, :"restrict_dependent_destroy.has_many")
  end

  # PostgreSQL constraints

  test "database rejects duplicate session tokens" do
    existing_cart = Cart.create!
    result = assert_database_violation(
      ActiveRecord::RecordNotUnique,
      PG::UniqueViolation,
      session_token: existing_cart.session_token
    )

    assert_equal "index_carts_on_session_token", constraint_name(result)
  end

  test "database rejects invalid status" do
    result = assert_database_violation(
      ActiveRecord::CheckViolation,
      PG::CheckViolation,
      status: "pending"
    )

    assert_equal "carts_status_check", constraint_name(result)
  end

  test "database rejects null session token" do
    result = assert_database_violation(
      ActiveRecord::NotNullViolation,
      PG::NotNullViolation,
      session_token: nil
    )

    assert_equal "session_token", column_name(result)
  end

  test "database rejects null status" do
    result = assert_database_violation(
      ActiveRecord::NotNullViolation,
      PG::NotNullViolation,
      status: nil
    )

    assert_equal "status", column_name(result)
  end

  test "database rejects nonexistent user id" do
    result = assert_database_violation(
      ActiveRecord::InvalidForeignKey,
      PG::ForeignKeyViolation,
      user_id: 9_000_000_000
    )

    assert_predicate constraint_name(result), :present?
  end

  test "database permits null user id" do
    cart = Cart.new(user_id: nil)

    assert cart.save!(validate: false)
    assert_nil cart.reload.user_id
  end

  private

  def create_user
    User.create!(phone: "9#{SecureRandom.random_number(10**9).to_s.rjust(9, "0")}")
  end

  def assert_database_violation(rails_class, postgres_class, **attributes)
    cart = Cart.new
    cart.assign_attributes(attributes)

    error = assert_raises(rails_class) do
      Cart.transaction(requires_new: true) { cart.save!(validate: false) }
    end

    assert_instance_of postgres_class, error.cause
    assert_equal "carts", error.cause.result.error_field(PG::Result::PG_DIAG_TABLE_NAME)
    error.cause.result
  end

  def constraint_name(result)
    result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  def column_name(result)
    result.error_field(PG::Result::PG_DIAG_COLUMN_NAME)
  end
end
