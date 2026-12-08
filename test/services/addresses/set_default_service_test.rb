require "test_helper"

class Addresses::SetDefaultServiceTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @user = User.create!(phone: "9876543210")
    @first_address = create_address(address_type: :home)
    @second_address = create_address(address_type: :office)
  end

  test "sets an address as default" do
    Addresses::SetDefaultService.new(user: @user, address_id: @first_address.id).call

    assert_predicate @first_address.reload, :is_default?
  end

  test "switches the default address" do
    @first_address.update!(is_default: true)

    Addresses::SetDefaultService.new(user: @user, address_id: @second_address.id).call

    assert_not @first_address.reload.is_default?
    assert_predicate @second_address.reload, :is_default?
  end

  test "keeps at most one default address" do
    @first_address.update!(is_default: true)

    Addresses::SetDefaultService.new(user: @user, address_id: @second_address.id).call

    assert_equal 1, @user.addresses.default_address.count
  end

  test "selecting the current default address is idempotent" do
    @first_address.update!(is_default: true)
    service = Addresses::SetDefaultService.new(user: @user, address_id: @first_address.id)

    2.times { service.call }

    assert_equal [@first_address.id], @user.addresses.default_address.ids
  end

  test "rejects an address owned by another user" do
    other_user = User.create!(phone: "9876543211")
    other_address = create_address(user: other_user, address_type: :other)

    assert_raises(ActiveRecord::RecordNotFound) do
      Addresses::SetDefaultService.new(user: @user, address_id: other_address.id).call
    end
  end

  test "returns the selected address" do
    result = Addresses::SetDefaultService.new(
      user: @user,
      address_id: @second_address.id
    ).call

    assert_equal @second_address, result
  end

  test "rolls back default switch when selected address fails validation" do
    @first_address.update!(is_default: true)
    @second_address.update_column(:pincode, "invalid")

    assert_raises(ActiveRecord::RecordInvalid) do
      Addresses::SetDefaultService.new(user: @user, address_id: @second_address.id).call
    end

    assert_predicate @first_address.reload, :is_default?
    assert_not @second_address.reload.is_default?
  end

  private

  def create_address(attributes = {})
    Address.create!(
      {
        user: @user,
        full_name: "Danish Iqbal",
        phone: "9876543210",
        address_line_1: "12 Battery Road",
        city: "Bengaluru",
        state: "Karnataka",
        pincode: "560001"
      }.merge(attributes)
    )
  end
end
