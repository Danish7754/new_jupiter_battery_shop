require "test_helper"

class AddressTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @user = User.create!(phone: "9876543210")
    @address = build_address
  end

  test "address with required attributes is valid" do
    assert_predicate @address, :valid?
  end

  test "address belongs to a user" do
    @address.save!

    assert_equal @user, @address.user
    assert_includes @user.addresses, @address
  end

  test "user can have multiple addresses" do
    first_address = @address.tap(&:save!)
    second_address = build_address(address_type: :office).tap(&:save!)

    assert_equal [first_address.id, second_address.id].sort, @user.addresses.ids.sort
  end

  test "required address fields are mandatory" do
    %i[full_name phone address_line_1 city state pincode].each do |attribute|
      address = build_address(attribute => "   ")

      assert_not address.valid?, "#{attribute} should be required"
      assert address.errors.of_kind?(attribute, :blank)
    end
  end

  test "user association is required" do
    @address.user = nil

    assert_not @address.valid?
    assert @address.errors.of_kind?(:user, :blank)
  end

  test "address line two and landmark are optional" do
    @address.address_line_2 = nil
    @address.landmark = nil

    assert_predicate @address, :valid?
  end

  test "invalid pincode is rejected" do
    ["012345", "12345", "1234567", "12A456"].each do |pincode|
      @address.pincode = pincode

      assert_not @address.valid?, "#{pincode.inspect} should be invalid"
      assert @address.errors.of_kind?(:pincode, :invalid)
    end
  end

  test "invalid address type is rejected" do
    @address.address_type = "warehouse"

    assert_not @address.valid?
    assert @address.errors.of_kind?(:address_type, :inclusion)
  end

  test "new address defaults to not being default" do
    assert_equal false, Address.new.is_default
  end

  test "nil default flag is rejected" do
    @address.is_default = nil

    assert_not @address.valid?
    assert @address.errors.of_kind?(:is_default, :inclusion)
  end

  test "string attributes are normalized" do
    address = build_address(
      full_name: "  Danish Iqbal  ",
      phone: "  9876543210  ",
      address_line_1: "  12 Battery Road  ",
      address_line_2: "  Floor 2  ",
      landmark: "  City Mall  ",
      city: "  Bengaluru  ",
      state: "  Karnataka  ",
      pincode: "  560001  "
    )

    assert_equal "Danish Iqbal", address.full_name
    assert_equal "9876543210", address.phone
    assert_equal "12 Battery Road", address.address_line_1
    assert_equal "Floor 2", address.address_line_2
    assert_equal "City Mall", address.landmark
    assert_equal "Bengaluru", address.city
    assert_equal "Karnataka", address.state
    assert_equal "560001", address.pincode
  end

  test "admin-owned customer address is rejected" do
    admin = User.create!(
      role: :admin,
      email: "admin@example.com",
      password: "correct-password",
      password_confirmation: "correct-password"
    )
    @address.user = admin

    assert_not @address.valid?
    assert_includes @address.errors[:user], "must be a customer"
  end

  test "default address scope returns only default addresses" do
    default_address = build_address(is_default: true).tap(&:save!)
    build_address(address_type: :office).save!

    assert_equal [default_address.id], Address.default_address.ids
  end

  test "latest first scope sorts by creation time then ID descending" do
    first_address = @address.tap(&:save!)
    same_time_address = build_address(address_type: :office).tap(&:save!)
    older_address = build_address(address_type: :other).tap(&:save!)
    timestamp = Time.current.change(usec: 0)
    first_address.update_column(:created_at, timestamp)
    same_time_address.update_column(:created_at, timestamp)
    older_address.update_column(:created_at, 1.minute.ago)

    scope = Address.where(id: [first_address.id, same_time_address.id, older_address.id])

    assert_equal [same_time_address.id, first_address.id, older_address.id], scope.latest_first.ids
  end

  test "database partial unique index allows only one default per user" do
    build_address(is_default: true).save!
    duplicate_default = build_address(is_default: true)

    error = assert_raises(ActiveRecord::RecordNotUnique) do
      Address.transaction(requires_new: true) do
        duplicate_default.save!(validate: false)
      end
    end

    assert_equal "index_addresses_on_default_user",
      error.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
  end

  test "different users can each have a default address" do
    other_user = User.create!(phone: "9876543211")
    first_default = build_address(is_default: true).tap(&:save!)
    second_default = build_address(user: other_user, is_default: true).tap(&:save!)

    assert_equal [first_default.id, second_default.id].sort, Address.default_address.ids.sort
  end

  test "database foreign key rejects a missing user" do
    address = build_address
    address.user_id = User.maximum(:id).to_i + 1

    assert_raises(ActiveRecord::InvalidForeignKey) do
      Address.transaction(requires_new: true) do
        address.save!(validate: false)
      end
    end
  end

  private

  def build_address(attributes = {})
    Address.new(
      {
        user: @user,
        full_name: "Danish Iqbal",
        phone: "9876543210",
        address_line_1: "12 Battery Road",
        city: "Bengaluru",
        state: "Karnataka",
        pincode: "560001",
        address_type: :home
      }.merge(attributes)
    )
  end
end
