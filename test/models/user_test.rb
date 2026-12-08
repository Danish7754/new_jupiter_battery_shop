require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "customer is valid without a password" do
    customer = User.new(phone: "9876543210")

    assert customer.valid?
    assert_nil customer.password_digest
  end

  test "customer requires a phone" do
    customer = User.new

    assert_not customer.valid?
    assert_includes customer.errors[:phone], "can't be blank"
  end

  test "new user defaults to customer role" do
    user = User.new

    assert_predicate user, :customer?
  end

  test "new user defaults to active status" do
    user = User.new

    assert_predicate user, :active?
  end

  test "admin requires a password" do
    admin = User.new(role: :admin, email: "admin@example.com")

    assert_not admin.valid?
    assert_includes admin.errors[:password_digest], "can't be blank"
  end

  test "admin authenticates with the correct password" do
    admin = User.new(
      role: :admin,
      email: "admin@example.com",
      password: "correct-password",
      password_confirmation: "correct-password"
    )

    assert admin.valid?
    assert_same admin, admin.authenticate("correct-password")
  end

  test "admin does not authenticate with an incorrect password" do
    admin = User.new(
      role: :admin,
      email: "admin@example.com",
      password: "correct-password",
      password_confirmation: "correct-password"
    )

    assert admin.valid?
    assert_equal false, admin.authenticate("incorrect-password")
  end

  test "email is normalized" do
    user = User.new(email: "  ADMIN@Example.COM  ")

    assert_equal "admin@example.com", user.email
  end

  test "phone is normalized" do
    user = User.new(phone: "  9876543210  ")

    assert_equal "9876543210", user.phone
  end

  test "duplicate phone is invalid" do
    existing_user = User.create!(phone: "9876543210")
    user = User.new(phone: existing_user.phone)

    assert_not user.valid?
    assert user.errors.of_kind?(:phone, :taken)
  end

  test "duplicate email is invalid" do
    existing_user = User.create!(phone: "9876543210", email: "customer@example.com")
    user = User.new(phone: "9876543211", email: existing_user.email)

    assert_not user.valid?
    assert user.errors.of_kind?(:email, :taken)
  end

  test "admin requires an email" do
    admin = User.new(role: :admin, password: "correct-password")

    assert_not admin.valid?
    assert admin.errors.added?(:email, :blank)
  end

  test "invalid role is rejected" do
    user = User.new(phone: "9876543210", role: "manager")

    assert_not user.valid?
    assert user.errors.of_kind?(:role, :inclusion)
  end

  test "invalid status is rejected" do
    user = User.new(phone: "9876543210", status: "pending")

    assert_not user.valid?
    assert user.errors.of_kind?(:status, :inclusion)
  end

  test "invalid email format is rejected" do
    user = User.new(phone: "9876543210", email: "invalid-email")

    assert_not user.valid?
    assert user.errors.of_kind?(:email, :invalid)
  end

  test "password shorter than 12 characters is rejected" do
    admin = User.new(role: :admin, email: "admin@example.com", password: "12345678901")

    assert_not admin.valid?
    assert admin.errors.added?(:password, :too_short, count: 12)
  end

  test "database rejects duplicate phones when validations are skipped" do
    existing_user = User.create!(phone: "9876543210")
    user = User.new(phone: existing_user.phone)

    error = assert_raises(ActiveRecord::RecordNotUnique) do
      User.transaction(requires_new: true) do
        user.save!(validate: false)
      end
    end

    assert_equal "index_users_on_phone", error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "database rejects invalid roles when validations are skipped" do
    user = User.new(phone: "9876543210", role: "manager")

    error = assert_raises(ActiveRecord::CheckViolation) do
      User.transaction(requires_new: true) do
        user.save!(validate: false)
      end
    end

    assert_equal "users_role_check", error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end
end
